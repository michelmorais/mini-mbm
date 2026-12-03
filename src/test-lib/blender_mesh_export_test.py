#!/usr/bin/env python3
# ----------------------------------------------------------------------------------------------------------------------|
# MIT License (MIT)                                                                                                     |
# Copyright (C) 2026 by Michel Braz de Morais <michel.braz.morais@gmail.com>                                            |
#                                                                                                                       |
# Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated          |
# documentation files (the "Software"), to deal in the Software without restriction, including without limitation      |
# the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
# permit persons to whom the Software is furnished to do so, subject to the following conditions:                       |
#                                                                                                                       |
# The above copyright notice and this permission notice shall be included in all copies or substantial portions of the  |
# Software.                                                                                                             |
#                                                                                                                       |
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
# WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
# COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR      |
# OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.      |
# ----------------------------------------------------------------------------------------------------------------------|

from __future__ import annotations

import importlib.util
import struct
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from types import SimpleNamespace
from unittest import mock


EXPORTER_PATH = Path(__file__).resolve().parents[2] / "editor" / "blender_mesh_export.py"
SPEC = importlib.util.spec_from_file_location("blender_mesh_export", EXPORTER_PATH)
assert SPEC and SPEC.loader
EXPORTER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(EXPORTER)
SKELETON_EXPORTER_PATH = Path(__file__).resolve().parents[2] / "editor" / "blender_mesh_skeleton_export.py"
SKELETON_SPEC = importlib.util.spec_from_file_location("blender_mesh_skeleton_export", SKELETON_EXPORTER_PATH)
assert SKELETON_SPEC and SKELETON_SPEC.loader
SKELETON_EXPORTER = importlib.util.module_from_spec(SKELETON_SPEC)
SKELETON_SPEC.loader.exec_module(SKELETON_EXPORTER)


class BlenderMeshExportTests(unittest.TestCase):
    class _Modifiers(list):
        def new(self, name: str, type: str):
            modifier = SimpleNamespace()
            modifier.name = name
            modifier.type = type
            modifier.use_collapse_triangulate = False
            self.append(modifier)
            return modifier

    class _Object:
        def __init__(self, name: str = "Mesh", object_type: str = "MESH") -> None:
            self.name = name
            self.type = object_type
            self.modifiers = BlenderMeshExportTests._Modifiers()
            self.animation_data = None
            self.data = SimpleNamespace(shape_keys=None)

        def visible_get(self) -> bool:
            return True

    @staticmethod
    def _args(ratio: float | None = 0.5, **overrides):
        values = {
            "decimate_ratio": ratio,
            "bake_animation": False,
            "animation_clip": None,
            "animation_source": None,
            "debug_steps": False,
        }
        values.update(overrides)
        return Namespace(**values)

    def test_unweighted_mesh_recovery(self) -> None:
        armature = SimpleNamespace(type="ARMATURE", data=SimpleNamespace(bones=[SimpleNamespace(name="Root")]))
        def mesh_object(name, weights):
            mesh = SimpleNamespace(
                vertices=[SimpleNamespace(groups=[SimpleNamespace(group=0, weight=w)] if w else []) for w in weights],
                loop_triangles=[SimpleNamespace(vertices=tuple(range(len(weights))))],
                calc_loop_triangles=lambda: None)
            evaluated = SimpleNamespace(to_mesh=lambda **kwargs: mesh, to_mesh_clear=mock.Mock())
            obj = SimpleNamespace(name=name, type="MESH", visible_get=lambda: True,
                                  vertex_groups=[SimpleNamespace(name="Root")],
                                  modifiers=[SimpleNamespace(type="ARMATURE", object=armature)],
                                  evaluated_get=lambda graph: evaluated, hide_set=mock.Mock())
            return obj, evaluated
        good, good_eval = mesh_object("Character", [1, 1, 1])
        partial, partial_eval = mesh_object("Accessory", [1, 0, 1])
        scene = SimpleNamespace(objects=[good, partial])
        bpy = SimpleNamespace(context=SimpleNamespace(evaluated_depsgraph_get=lambda: None))
        with mock.patch.object(EXPORTER, "bpy", bpy, create=True), \
                mock.patch.object(EXPORTER, "get_canonical_armature_object", return_value=armature):
            with self.assertRaisesRegex(RuntimeError, "Accessory: 1/3"):
                EXPORTER.resolve_unweighted_meshes(scene, "fail")
            self.assertFalse(EXPORTER.resolve_unweighted_meshes(scene, "bake"))
            partial.hide_set.assert_not_called()
            self.assertTrue(EXPORTER.resolve_unweighted_meshes(scene, "skip"))
            partial.hide_set.assert_called_once_with(True)
            good.hide_set.assert_not_called()
            self.assertEqual(partial_eval.to_mesh_clear.call_count, 3)
            self.assertEqual(good_eval.to_mesh_clear.call_count, 3)
            with self.assertRaisesRegex(RuntimeError, "Cannot skip all"):
                EXPORTER.resolve_unweighted_meshes(SimpleNamespace(objects=[partial]), "skip")
            self.assertTrue(EXPORTER.resolve_unweighted_meshes(SimpleNamespace(objects=[good]), "fail"))

    def test_large_subset_chunks_preserve_semantic_texture_roles(self) -> None:
        vertex_count = EXPORTER.MAX_MBM_SUBSET_VERTICES + 3
        vertices = [{"x": float(index)} for index in range(vertex_count)]
        subset = {
            "name": "material",
            "texture": "diffuse.png",
            "extraTextures": [
                {"role": EXPORTER.TEXTURE_ROLE_NORMAL, "texture": "normal.png"},
                {"role": EXPORTER.TEXTURE_ROLE_EMISSIVE, "texture": "emissive.png"},
            ],
            "vertices": vertices,
            "indices": list(range(1, vertex_count + 1)),
        }

        chunks = EXPORTER.split_subset_for_uint16_indices(subset)

        self.assertGreater(len(chunks), 1)
        for chunk in chunks:
            self.assertEqual(chunk["texture"], "diffuse.png")
            self.assertEqual(chunk["extraTextures"], subset["extraTextures"])
            self.assertIsNot(chunk["extraTextures"], subset["extraTextures"])

    def test_facial_export_excludes_normal_mapping_role(self) -> None:
        static_args = Namespace(exclude_texture_role=[], include_facial=False)
        facial_args = Namespace(exclude_texture_role=[], include_facial=True)
        explicit_args = Namespace(exclude_texture_role=["normal"], include_facial=True)
        static_fallback_args = Namespace(exclude_texture_role=[], include_facial=True)

        self.assertNotIn("normal", EXPORTER.effective_excluded_texture_roles(static_args))
        self.assertIn("normal", EXPORTER.effective_excluded_texture_roles(facial_args))
        self.assertIn("normal", EXPORTER.effective_excluded_texture_roles(explicit_args))
        self.assertNotIn("normal", EXPORTER.effective_excluded_texture_roles(static_fallback_args, False))

    def test_source_object_catalog_keeps_visible_mesh_names(self) -> None:
        hidden = self._Object("Hidden")
        hidden.visible_get = lambda: False
        scene = SimpleNamespace(objects=[self._Object("Head"), self._Object("Head"), hidden,
                                         self._Object("Eye.L")])

        self.assertEqual(EXPORTER.source_object_names(scene), ["Eye.L", "Head"])
        self.assertEqual(EXPORTER.source_object_catalog_path("/tmp/megan.msh"),
                         "/tmp/megan_mbm_objects.lua")

    def test_canonical_bind_reference_restores_animation_and_object_state(self) -> None:
        class Matrix:
            def __init__(self, value):
                self.value = value

            def copy(self):
                return Matrix(self.value)

        scene = SimpleNamespace(frame_current=7, objects=[])

        def frame_set(frame):
            scene.frame_current = frame

        scene.frame_set = frame_set
        armature = SimpleNamespace(
            name="Rig", type="ARMATURE", matrix_world=Matrix("bind"),
            animation_data=SimpleNamespace(action="Walking", use_nla=True),
            data=SimpleNamespace(pose_position="POSE"),
        )
        mesh = SimpleNamespace(
            name="Mesh", type="MESH", matrix_world=Matrix("bind-mesh"),
            animation_data=SimpleNamespace(action="MeshAction", use_nla=True),
        )
        scene.objects = [armature, mesh]
        reference = EXPORTER.capture_canonical_bind_transforms(scene)
        fake_bpy = SimpleNamespace(
            context=SimpleNamespace(view_layer=SimpleNamespace(update=mock.Mock()))
        )

        with mock.patch.object(EXPORTER, "bpy", fake_bpy, create=True):
            with EXPORTER.canonical_bind_reference(scene, 1, reference):
                self.assertEqual(scene.frame_current, 1)
                self.assertIsNone(armature.animation_data.action)
                self.assertIsNone(mesh.animation_data.action)
                self.assertFalse(armature.animation_data.use_nla)
                self.assertEqual(armature.data.pose_position, "REST")
                self.assertEqual(armature.matrix_world.value, "bind")
                self.assertEqual(mesh.matrix_world.value, "bind-mesh")
                armature.matrix_world = Matrix("animated")

        self.assertEqual(scene.frame_current, 7)
        self.assertEqual(armature.animation_data.action, "Walking")
        self.assertEqual(mesh.animation_data.action, "MeshAction")
        self.assertTrue(armature.animation_data.use_nla)
        self.assertEqual(armature.data.pose_position, "POSE")
        self.assertEqual(armature.matrix_world.value, "bind")

    def test_facial_vertices_align_by_source_association_after_reordering(self) -> None:
        base = [
            {"sourceObject": "Body", "sourceVertex": 1, "sourceLoop": 11, "x": 1.0},
            {"sourceObject": "Body", "sourceVertex": 2, "sourceLoop": 12, "x": 2.0},
        ]
        evaluated = [dict(base[1], x=20.0), dict(base[0], x=10.0)]
        aligned = EXPORTER.align_facial_vertices(base, evaluated, "Body", "jawOpen")
        self.assertEqual([v["x"] for v in aligned], [10.0, 20.0])

    def test_canonical_scale_normalizes_meshy_near_unit_noise(self) -> None:
        scale = SimpleNamespace(x=1.000047, y=1.000006, z=1.000001)

        self.assertEqual(EXPORTER.normalize_canonical_scale(scale), (1.0, 1.0, 1.0))

    def test_canonical_scale_preserves_intentional_scale(self) -> None:
        for scale in (
            SimpleNamespace(x=1.0002, y=1.0002, z=1.0002),
            SimpleNamespace(x=1.1, y=1.0, z=1.0),
            SimpleNamespace(x=-1.0, y=1.0, z=1.0),
        ):
            with self.subTest(scale=scale):
                self.assertEqual(
                    EXPORTER.normalize_canonical_scale(scale),
                    (float(scale.x), float(scale.y), float(scale.z)),
                )

    def test_uniform_scale_if_small_uses_any_dimension_below_three(self) -> None:
        self.assertTrue(EXPORTER.should_apply_uniform_scale_if_small((2.99, 8.0, 12.0)))
        self.assertTrue(EXPORTER.should_apply_uniform_scale_if_small((8.0, 2.0, 12.0)))
        self.assertTrue(EXPORTER.should_apply_uniform_scale_if_small((8.0, 12.0, 0.5)))
        self.assertFalse(EXPORTER.should_apply_uniform_scale_if_small((3.0, 8.0, 12.0)))
        self.assertFalse(EXPORTER.should_apply_uniform_scale_if_small((8.0, 12.0, 20.0)))

    def test_uniform_scale_if_small_flag_is_opt_in_for_cli(self) -> None:
        base = EXPORTER.parse_args(["--input", "source.fbx", "--output", "mesh.msh"])
        enabled = EXPORTER.parse_args([
            "--input", "source.fbx", "--output", "mesh.msh", "--uniform-scale-if-small",
        ])

        self.assertFalse(base.uniform_scale_if_small)
        self.assertTrue(enabled.uniform_scale_if_small)

    def test_scene_mesh_dimensions_use_evaluated_world_bounds(self) -> None:
        class IdentityMatrix:
            def __matmul__(self, value):
                return value

        vertices = [
            SimpleNamespace(co=SimpleNamespace(x=-1.0, y=-2.0, z=-3.0)),
            SimpleNamespace(co=SimpleNamespace(x=4.0, y=6.0, z=5.0)),
        ]
        mesh = SimpleNamespace(vertices=vertices)
        evaluated = SimpleNamespace(
            matrix_world=IdentityMatrix(),
            to_mesh=lambda **kwargs: mesh,
            to_mesh_clear=mock.Mock(),
        )
        obj = SimpleNamespace(
            type="MESH",
            visible_get=lambda: True,
            evaluated_get=lambda depsgraph: evaluated,
        )
        scene = SimpleNamespace(objects=[obj])
        fake_bpy = SimpleNamespace(
            context=SimpleNamespace(evaluated_depsgraph_get=lambda: object()),
        )

        with mock.patch.object(EXPORTER, "bpy", fake_bpy, create=True):
            dimensions = EXPORTER.scene_mesh_dimensions(scene)

        self.assertEqual(dimensions, (5.0, 8.0, 8.0))
        evaluated.to_mesh_clear.assert_called_once_with()

    def test_material_ignores_image_node_without_pixel_data_or_file(self) -> None:
        image = SimpleNamespace(has_data=False, filepath="", packed_file=None)
        image.save = mock.Mock(side_effect=AssertionError("empty image must not be saved"))
        base_color = SimpleNamespace(
            type="TEX_IMAGE",
            image=image,
            outputs=[SimpleNamespace(links=[SimpleNamespace(
                to_node=SimpleNamespace(type="BSDF_PRINCIPLED"),
                to_socket=SimpleNamespace(name="Base Color"),
            )])],
        )
        material = SimpleNamespace(
            name="Material",
            use_nodes=True,
            node_tree=SimpleNamespace(nodes=[base_color]),
        )

        primary, extras = EXPORTER.get_material_texture_paths(
            material, 1, "/tmp", normalize_textures=True,
        )

        self.assertEqual(primary, "")
        self.assertEqual(extras, [])
        image.save.assert_not_called()

    def test_lazy_packed_gltf_image_is_loaded_before_usable_data_check(self) -> None:
        class LazyPixels:
            def __init__(self, image):
                self.image = image

            def __len__(self):
                return 4

            def __getitem__(self, index):
                self.image.has_data = True
                return 0.5

        image = SimpleNamespace(has_data=False, filepath="", packed_file=object())
        image.pixels = LazyPixels(image)

        self.assertTrue(EXPORTER._image_has_usable_data(image))
        self.assertTrue(image.has_data)

    def test_empty_fbx_image_alias_reuses_extracted_texture_with_same_basename(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            extracted = Path(folder) / "Body_Diffuse.png"
            extracted.write_bytes(b"png-data")
            image = SimpleNamespace(
                has_data=False,
                filepath="/missing/source/Body_Diffuse.png",
                packed_file=None,
                source="FILE",
                name="base_color_texture",
                as_pointer=lambda: 123,
            )
            image.save = mock.Mock(side_effect=AssertionError("empty alias must not be saved"))
            node = SimpleNamespace(
                type="TEX_IMAGE",
                image=image,
                image_user=None,
                outputs=[SimpleNamespace(links=[SimpleNamespace(
                    to_node=SimpleNamespace(type="BSDF_PRINCIPLED"),
                    to_socket=SimpleNamespace(name="Base Color"),
                )])],
            )
            material = SimpleNamespace(
                name="Eyes",
                use_nodes=True,
                node_tree=SimpleNamespace(nodes=[node]),
            )

            with mock.patch.object(EXPORTER, "bpy", SimpleNamespace(
                    path=SimpleNamespace(abspath=lambda value: value)), create=True):
                primary, extras = EXPORTER.get_material_texture_paths(
                    material, 1, folder, normalize_textures=True, output_stem="character",
                )

            self.assertEqual(primary, str(Path(folder) / "character_Eyes_diffuse.png"))
            self.assertEqual(Path(primary).read_bytes(), b"png-data")
            self.assertEqual(extras, [])
            image.save.assert_not_called()

    def test_texture_normalization_keeps_renamed_original_when_png_conversion_fails(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "source.webp"
            source.write_bytes(b"webp-data")
            image = SimpleNamespace(
                has_data=True,
                filepath=str(source),
                filepath_raw=str(source),
                file_format="WEBP",
                as_pointer=lambda: 987,
                save=mock.Mock(side_effect=RuntimeError("PNG encoder failed")),
            )

            result = EXPORTER._normalized_texture_path(
                image, folder, "Robot", "Body.Material", "diffuse", str(source)
            )

            self.assertEqual(result, str(Path(folder) / "Robot_Body-Material_diffuse.webp"))
            self.assertEqual(Path(result).read_bytes(), b"webp-data")

    def test_static_decimation_adds_collapse_modifier(self) -> None:
        mesh = self._Object()
        scene = type("Scene", (), {"objects": [mesh]})()

        modified = EXPORTER.prepare_static_decimation(scene, self._args(0.25))

        self.assertEqual(modified, 1)
        self.assertEqual(len(mesh.modifiers), 1)
        self.assertEqual(mesh.modifiers[0].decimate_type, "COLLAPSE")
        self.assertEqual(mesh.modifiers[0].ratio, 0.25)
        self.assertTrue(mesh.modifiers[0].use_collapse_triangulate)

    def test_static_decimation_rejects_armature(self) -> None:
        scene = type("Scene", (), {"objects": [self._Object("Rig", "ARMATURE")]})()
        with self.assertRaisesRegex(RuntimeError, "contains an armature"):
            EXPORTER.prepare_static_decimation(scene, self._args())

    def test_static_decimation_rejects_shape_keys(self) -> None:
        mesh = self._Object()
        mesh.data.shape_keys = object()
        scene = type("Scene", (), {"objects": [mesh]})()
        with self.assertRaisesRegex(RuntimeError, "has shape keys"):
            EXPORTER.prepare_static_decimation(scene, self._args())

    def test_decimation_ratio_validation(self) -> None:
        for invalid in (0.0, -0.1, 1.01, float("inf"), float("nan")):
            with self.subTest(ratio=invalid), self.assertRaisesRegex(RuntimeError, "Decimate ratio"):
                EXPORTER.get_decimation_ratio(self._args(invalid))

    def test_facial_geometry_signature_canonicalizes_signed_zero(self) -> None:
        base = {
            "vertices": [
                {"x": 0.0, "y": 1.0, "z": 2.0, "nx": 0.0, "ny": 1.0, "nz": 0.0},
                {"x": 1.0, "y": 0.0, "z": 2.0, "nx": 0.0, "ny": 1.0, "nz": 0.0},
                {"x": 0.0, "y": 0.0, "z": 3.0, "nx": 0.0, "ny": 1.0, "nz": 0.0},
            ],
            "indices": [1, 2, 3],
        }
        signed_zero = {**base, "vertices": [dict(vertex) for vertex in base["vertices"]]}
        signed_zero["vertices"][0]["x"] = struct.unpack("<f", b"\x00\x00\x00\x80")[0]
        self.assertEqual(EXPORTER.facial_geometry_signature([base])[0],
                         EXPORTER.facial_geometry_signature([signed_zero])[0])

    def test_facial_payloads_write_target_and_clip_headers(self) -> None:
        asset = {
            "meshId": 11, "geometrySignature": 22, "vertexCount": 1,
            "targets": [{"id": 33, "name": "jawOpen", "convention": "ARKit",
                         "defaultWeight": 0.0, "positionDeltas": [(1.0, 2.0, 3.0)]}],
            "clips": [{"id": 44, "name": "Face", "duration": 1.0, "loop": True,
                       "interpolation": "linear", "keys": [
                           {"time": 0.0, "weights": [0.0]},
                           {"time": 1.0, "weights": [1.0]},
                       ]}],
        }
        targets = EXPORTER.build_facial_targets_payload_v11(asset)
        clips = EXPORTER.build_facial_clips_payload_v11(asset)
        self.assertEqual(struct.unpack_from("<QQII", targets, 0), (11, 22, 1, 1))
        self.assertEqual(struct.unpack_from("<QI", clips, 0), (11, 1))

    def test_facial_reverse_metadata_ids_accept_hex_and_fallback(self) -> None:
        self.assertEqual(EXPORTER.facial_metadata_id("0011223344556677", 0), 0x0011223344556677)
        self.assertEqual(EXPORTER.facial_metadata_id(301, 0), 301)
        self.assertEqual(EXPORTER.facial_metadata_id("not-an-id", 99), 99)
        self.assertEqual(EXPORTER.facial_metadata_id(None, 101), 101)

    def test_facial_reverse_delta_uses_canonical_reflection_and_rotation(self) -> None:
        self.assertEqual(SKELETON_EXPORTER._facial_delta_to_blender(
            [1.0, 2.0, 3.0], None, True), (-1.0, 2.0, 3.0))
        rotated = SKELETON_EXPORTER._facial_delta_to_blender(
            {"x": 1.0, "y": 0.0, "z": 0.0}, (0.0, 0.0, 90.0), False)
        self.assertAlmostEqual(rotated[0], 0.0, places=6)
        self.assertAlmostEqual(rotated[1], 1.0, places=6)

    def test_facial_clip_interpolation_preserves_explicit_step_mode(self) -> None:
        self.assertEqual(SKELETON_EXPORTER.facial_clip_interpolation({"interpolation": 0}), 0)
        self.assertEqual(SKELETON_EXPORTER.facial_clip_interpolation({"interpolation": "0"}), 0)
        self.assertEqual(SKELETON_EXPORTER.facial_clip_interpolation({"interpolation": 1}), 1)
        self.assertEqual(SKELETON_EXPORTER.facial_clip_interpolation({}), 1)


if __name__ == "__main__":
    unittest.main()
