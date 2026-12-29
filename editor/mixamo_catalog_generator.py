#!/usr/bin/env python3
# ┌───────────────────────────────────────────────────────────────────────────────────────────────────────────────────┐
# │ MIT License (MIT)                                                                                               │
# │ Copyright (C) 2026 by Michel Braz de Morais                                                                     │
# │                                                                                                                 │
# │ Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated    │
# │ documentation files (the "Software"), to deal in the Software without restriction, including without limitation │
# │ the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and │
# │ to permit persons to whom the Software is furnished to do so, subject to the following conditions:              │
# │                                                                                                                 │
# │ The above copyright notice and this permission notice shall be included in all copies or substantial portions   │
# │ of the Software.                                                                                                │
# │                                                                                                                 │
# │ THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED  │
# │ TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL  │
# │ THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF   │
# │ CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER        │
# │ DEALINGS IN THE SOFTWARE.                                                                                       │
# └───────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘

"""Build a small Lua catalog from a local Mixamo package without embedding FBX data."""

from __future__ import annotations

import argparse
import csv
import hashlib
import importlib.util
import json
import math
import os
from pathlib import Path, PurePosixPath
import re
import sys
from typing import Any
import uuid


SCHEMA = "mini-mbm-skeletal-catalog-1"
PARAMETER_FIELDS = (
    "motion_id", "name", "category", "english_description", "api_status",
    "supports_inplace", "loopable", "default_frame_length", "duration",
    "parameter_count", "parameter_defaults", "gms_hash_json", "product_category",
)


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        if not reader.fieldnames:
            raise RuntimeError(f"CSV has no header: {path}")
        return [dict(row) for row in reader]


def find_index(root: Path, name: str) -> Path:
    preferred = root / name
    if preferred.is_file():
        return preferred
    candidates = sorted(path for path in root.rglob(name) if path.is_file())
    if len(candidates) != 1:
        raise RuntimeError(f"Expected one {name} under {root}; found {len(candidates)}.")
    return candidates[0]


def parse_bool(value: str, field_name: str) -> bool:
    normalized = str(value or "").strip().lower()
    if normalized in ("true", "1", "yes"):
        return True
    if normalized in ("false", "0", "no"):
        return False
    raise RuntimeError(f"Invalid boolean in {field_name}: {value!r}")


def parse_integer(value: str, field_name: str, minimum: int = 0) -> int:
    try:
        parsed = int(str(value).strip())
    except (TypeError, ValueError) as exc:
        raise RuntimeError(f"Invalid integer in {field_name}: {value!r}") from exc
    if parsed < minimum:
        raise RuntimeError(f"Value below {minimum} in {field_name}: {value!r}")
    return parsed


def parse_number(value: str, field_name: str, minimum: float | None = None) -> float:
    try:
        parsed = float(str(value).strip())
    except (TypeError, ValueError) as exc:
        raise RuntimeError(f"Invalid number in {field_name}: {value!r}") from exc
    if not math.isfinite(parsed) or (minimum is not None and parsed < minimum):
        raise RuntimeError(f"Invalid number in {field_name}: {value!r}")
    return parsed


def parse_json(value: str, field_name: str) -> Any:
    try:
        return json.loads(value)
    except (TypeError, json.JSONDecodeError) as exc:
        raise RuntimeError(f"Invalid JSON in {field_name}.") from exc


def source_file_index(root: Path) -> dict[str, list[Path]]:
    parts = sorted(root.glob("mixamo_pacote_completo_editor_parte_*_de_4"))
    if (root / "animation").is_dir():
        parts.insert(0, root)
    result: dict[str, list[Path]] = {}
    for part in parts:
        animation_dir = part / "animation"
        if not animation_dir.is_dir():
            continue
        for path in animation_dir.iterdir():
            if path.is_file() and path.suffix.lower() == ".fbx":
                key = f"animation/{path.name}"
                result.setdefault(key, []).append(path)
    return result


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        while True:
            block = source.read(1024 * 1024)
            if not block:
                break
            digest.update(block)
    return digest.hexdigest()


def check_cancel_requested(cancel_file: str) -> None:
    if cancel_file and Path(cancel_file).is_file():
        raise RuntimeError("Catalog generation canceled by user.")


def index_source_clip_names(entries: list[dict[str, Any]], source_root: Path,
                            status_file: str, cancel_file: str) -> None:
    try:
        import bpy  # type: ignore
    except Exception as exc:
        raise RuntimeError("Clip-name indexing requires Blender's Python.") from exc

    exporter_path = Path(__file__).with_name("blender_mesh_export.py")
    spec = importlib.util.spec_from_file_location("mini_mbm_blender_mesh_export", exporter_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load Blender animation scanner: {exporter_path}")
    exporter = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(exporter)
    exporter.bpy = bpy

    total = len(entries)
    root = source_root.resolve()
    for index, entry in enumerate(entries, start=1):
        check_cancel_requested(cancel_file)
        source_path = root / entry["sourceRelativePath"]
        if index == 1 or index == total or index % 10 == 0:
            write_status(status_file,
                         f"progress\t{index}\t{total}\t{source_path.name}")
        try:
            exporter.import_source(str(source_path))
            armature = exporter.get_canonical_armature_object(bpy.context.scene)
            if armature is None:
                clip_names = []
            else:
                clip_names = [clip["name"] for clip in
                              exporter.discover_skeletal_source_clips(armature)]
            entry["sourceClipNames"] = clip_names
        except Exception as exc:
            raise RuntimeError(
                f"Could not inspect skeletal clip names in {entry['sourceRelativePath']}: {exc}") from exc
        finally:
            try:
                exporter.clear_scene()
            except Exception:
                pass
            for action in list(bpy.data.actions):
                try:
                    bpy.data.actions.remove(action)
                except Exception:
                    pass
            purge_orphans = getattr(bpy.data, "orphans_purge", None)
            if callable(purge_orphans):
                try:
                    purge_orphans(do_local_ids=True, do_linked_ids=True, do_recursive=True)
                except (RuntimeError, TypeError):
                    pass


def build_catalog(package_root: Path, verify_sha256: bool,
                  cancel_file: str = "", status_file: str = "") -> dict[str, Any]:
    root = package_root.resolve()
    parameter_path = find_index(root, "mixamo_api_parameters.csv")
    metadata_path = find_index(root, "metadata.csv")
    hashes_path = find_index(root, "SHA256SUMS_animation.csv")
    static_path = find_index(root, "static_clips.csv")

    parameters = read_csv(parameter_path)
    metadata = read_csv(metadata_path)
    checksums = read_csv(hashes_path)
    static_rows = read_csv(static_path)

    for row_index, row in enumerate(parameters, start=2):
        missing = [field for field in PARAMETER_FIELDS if field not in row]
        if missing:
            raise RuntimeError(f"Parameter CSV is missing columns {missing} at row {row_index}.")

    parameters_by_id: dict[str, dict[str, str]] = {}
    for row in parameters:
        motion_id = (row.get("motion_id") or "").strip()
        if not re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", motion_id):
            raise RuntimeError(f"Invalid motion_id in parameter CSV: {motion_id!r}")
        if motion_id in parameters_by_id:
            raise RuntimeError(f"Duplicate motion_id in parameter CSV: {motion_id}")
        parameters_by_id[motion_id] = row

    metadata_by_id: dict[str, dict[str, str]] = {}
    metadata_by_file: dict[str, dict[str, str]] = {}
    for row in metadata:
        motion_id = (row.get("motion_id") or "").strip()
        relative_file = (row.get("file") or "").replace("\\", "/").strip()
        if not motion_id or not relative_file:
            raise RuntimeError("Metadata row is missing motion_id or file path.")
        if motion_id in metadata_by_id or relative_file in metadata_by_file:
            raise RuntimeError(f"Duplicate metadata ID or file path: {motion_id} / {relative_file}")
        metadata_by_id[motion_id] = row
        metadata_by_file[relative_file] = row

    checksum_by_file: dict[str, dict[str, str]] = {}
    for row in checksums:
        relative_file = (row.get("path") or "").replace("\\", "/").strip()
        if not relative_file or relative_file in checksum_by_file:
            raise RuntimeError(f"Duplicate or empty checksum path: {relative_file!r}")
        checksum_by_file[relative_file] = row

    if set(parameters_by_id) != set(metadata_by_id):
        raise RuntimeError("Parameter CSV and metadata.csv do not contain the same motion IDs.")
    if set(metadata_by_file) != set(checksum_by_file):
        raise RuntimeError("metadata.csv and SHA256SUMS_animation.csv paths do not match.")

    files_by_relative_path = source_file_index(root)
    actual_source_count = sum(len(paths) for paths in files_by_relative_path.values())
    if actual_source_count != len(metadata):
        raise RuntimeError(
            f"Expected {len(metadata)} FBX files from metadata; found {actual_source_count}."
        )

    static_by_file: dict[str, dict[str, str]] = {}
    for row in static_rows:
        name = Path((row.get("file") or "").replace("\\", "/")).name
        if not name or name in static_by_file:
            raise RuntimeError(f"Duplicate or empty static-clip filename: {name!r}")
        static_by_file[name] = row

    if len(static_by_file) != 129:
        raise RuntimeError(f"Expected 129 static-pose rows; found {len(static_by_file)}.")

    entries: list[dict[str, Any]] = []
    used_source_paths: set[str] = set()
    category_count = 0
    for motion_id, parameter_row in parameters_by_id.items():
        check_cancel_requested(cancel_file)
        metadata_row = metadata_by_id[motion_id]
        relative_file = (metadata_row.get("file") or "").replace("\\", "/").strip()
        pure_file = PurePosixPath(relative_file)
        if pure_file.is_absolute() or ".." in pure_file.parts or len(pure_file.parts) < 2:
            raise RuntimeError(f"Unsafe or invalid FBX path in metadata: {relative_file}")
        checksum_row = checksum_by_file.get(relative_file)
        if not checksum_row:
            raise RuntimeError(f"Checksum entry was not found for {relative_file}.")
        sha256 = (checksum_row.get("sha256") or "").lower()
        if not re.fullmatch(r"[0-9a-f]{64}", sha256):
            raise RuntimeError(f"Invalid SHA-256 for {relative_file}.")
        expected_size = parse_integer(checksum_row.get("size_bytes", ""),
                                      f"size_bytes for {relative_file}", 1)

        candidates = files_by_relative_path.get(relative_file, [])
        if len(candidates) != 1:
            raise RuntimeError(f"Expected one FBX for {relative_file}; found {len(candidates)}.")
        source_path = candidates[0]
        actual_size = source_path.stat().st_size
        if actual_size != expected_size:
            raise RuntimeError(
                f"FBX size mismatch for {relative_file}: index={expected_size}, actual={actual_size}."
            )
        if verify_sha256 and sha256_file(source_path) != sha256:
            raise RuntimeError(f"FBX SHA-256 mismatch for {relative_file}.")

        parameter_names = parse_json(parameter_row.get("parameter_names", ""),
                                     f"parameter_names for {motion_id}")
        parameter_defaults = parse_json(parameter_row.get("parameter_defaults", ""),
                                        f"parameter_defaults for {motion_id}")
        gms_data = parse_json(parameter_row.get("gms_hash_json", ""),
                              f"gms_hash_json for {motion_id}")
        if not isinstance(parameter_names, list) or not isinstance(parameter_defaults, list) or \
                len(parameter_names) != len(parameter_defaults) or \
                len(parameter_names) != parse_integer(parameter_row.get("parameter_count", ""),
                                                       f"parameter_count for {motion_id}"):
            raise RuntimeError(f"Parameter name/default count mismatch for {motion_id}.")
        normalized_parameters: list[dict[str, Any]] = []
        for name, pair in zip(parameter_names, parameter_defaults):
            if not isinstance(name, str) or not isinstance(pair, list) or len(pair) != 2 or pair[0] != name:
                raise RuntimeError(f"Malformed parameter default for {motion_id}.")
            if isinstance(pair[1], bool) or not isinstance(pair[1], (int, float)) or \
                    not math.isfinite(float(pair[1])):
                raise RuntimeError(f"Non-numeric parameter default for {motion_id}.")
            normalized_parameters.append({"name": name, "default": float(pair[1])})
        if not isinstance(gms_data, dict):
            raise RuntimeError(f"Malformed gms_hash_json for {motion_id}.")
        if gms_data.get("params") != parameter_defaults:
            raise RuntimeError(f"Parameter defaults disagree with gms_hash_json for {motion_id}.")
        trim = gms_data.get("trim")
        if not isinstance(trim, list) or len(trim) != 2 or any(
                not isinstance(value, (int, float)) or not math.isfinite(float(value)) for value in trim):
            raise RuntimeError(f"Malformed trim defaults for {motion_id}.")
        model_id = gms_data.get("model-id")
        mirror = gms_data.get("mirror")
        in_place = gms_data.get("inplace")
        arm_space = gms_data.get("arm-space")
        if isinstance(model_id, bool) or not isinstance(model_id, int) or model_id<0 or \
                not isinstance(mirror, bool) or not isinstance(in_place, bool) or \
                isinstance(arm_space, bool) or not isinstance(arm_space, (int, float)) or \
                not math.isfinite(float(arm_space)):
            raise RuntimeError(f"Malformed Mixamo options for {motion_id}.")

        name = (parameter_row.get("name") or metadata_row.get("prompt") or "").strip()
        description = (parameter_row.get("english_description") or
                       metadata_row.get("description") or name).strip()
        category = (parameter_row.get("category") or "").strip()
        if not name or not description:
            raise RuntimeError(f"Missing name/description for {motion_id}.")
        if category:
            category_count += 1

        source_relative_path = source_path.relative_to(root).as_posix()
        if source_relative_path in used_source_paths:
            raise RuntimeError(f"Multiple motion IDs resolve to the same FBX: {source_relative_path}")
        used_source_paths.add(source_relative_path)
        static_row = static_by_file.get(source_path.name)
        indexed_frames = parse_integer(metadata_row.get("frames", ""),
                                       f"frames for {motion_id}", 1)
        entry: dict[str, Any] = {
            "id": motion_id.lower(),
            "name": name,
            "description": description,
            "category": category,
            "kind": "static_pose" if static_row else "motion",
            "sourceRelativePath": source_relative_path,
            "sourceSizeBytes": expected_size,
            "sourceSha256": sha256,
            "payloadFile": f"payload/{motion_id.lower()}.skeletal.lua",
            "indexedFrames": indexed_frames,
            "apiStatus": (parameter_row.get("api_status") or "").strip(),
            "supportsInplace": parse_bool(parameter_row.get("supports_inplace", ""),
                                           f"supports_inplace for {motion_id}"),
            "loopable": parse_bool(parameter_row.get("loopable", ""),
                                   f"loopable for {motion_id}"),
            "catalogDurationSeconds": parse_number(parameter_row.get("duration", ""),
                                                     f"duration for {motion_id}", 0.0),
            "defaultFrameLength": parse_integer(parameter_row.get("default_frame_length", ""),
                                                  f"default_frame_length for {motion_id}"),
            "parameterCount": len(normalized_parameters),
            "parameterDefaults": normalized_parameters,
            "mixamoOptions": {
                "modelId": model_id,
                "mirror": mirror,
                "trim": [float(trim[0]), float(trim[1])],
                "inplace": in_place,
                "armSpace": float(arm_space),
            },
            "productCategory": (parameter_row.get("product_category") or "").strip(),
        }
        if static_row:
            entry["staticInfo"] = {
                "frames": parse_integer(static_row.get("frames", ""),
                                         f"static frames for {motion_id}", 1),
                "curveCount": parse_integer(static_row.get("num_curves", ""),
                                             f"static num_curves for {motion_id}"),
                "movingCurveCount": parse_integer(static_row.get("moving_curves", ""),
                                                   f"static moving_curves for {motion_id}"),
                "maxRange": parse_number(static_row.get("max_range", ""),
                                          f"static max_range for {motion_id}", 0.0),
                "reason": (static_row.get("reason") or "").strip(),
            }
        entries.append(entry)

    if set(static_by_file) != {entry["sourceRelativePath"].rsplit("/", 1)[-1]
                              for entry in entries if entry["kind"] == "static_pose"}:
        raise RuntimeError("Static-pose index and catalog classification do not match.")

    entries.sort(key=lambda entry: (
        entry["kind"], entry["category"].casefold(), entry["name"].casefold(),
        entry["description"].casefold(), entry["id"],
    ))
    index_source_clip_names(entries, root, status_file, cancel_file)
    motion_count = sum(1 for entry in entries if entry["kind"] == "motion")
    static_count = len(entries) - motion_count
    return {
        "schema": SCHEMA,
        "sourcePackage": root.name or "local-fbx",
        "sourceRoot": str(root),
        "sourceFileCount": actual_source_count,
        "totals": {
            "entryCount": len(entries),
            "motionCount": motion_count,
            "staticPoseCount": static_count,
            "categorizedCount": category_count,
            "uncategorizedCount": len(entries) - category_count,
        },
        "entries": entries,
    }


def build_custom_catalog(source_root: Path, metadata_root: Path | None,
                         selected_files: list[Path], verify_sha256: bool,
                         cancel_file: str = "", status_file: str = "") -> tuple[dict[str, Any], dict[str, Any]]:
    root = source_root.resolve()
    if not root.is_dir():
        raise RuntimeError(f"FBX source folder does not exist: {root}")
    if selected_files:
        sources = []
        seen_sources: set[Path] = set()
        for selected in selected_files:
            path = selected.expanduser().resolve()
            if not path.is_file() or path.suffix.lower() != ".fbx":
                raise RuntimeError(f"Selected source is not an FBX file: {path}")
            try:
                path.relative_to(root)
            except ValueError as exc:
                raise RuntimeError(f"Selected FBX is outside the source folder: {path}") from exc
            if path not in seen_sources:
                sources.append(path)
                seen_sources.add(path)
    else:
        sources = sorted(path for path in root.rglob("*")
                         if path.is_file() and path.suffix.lower() == ".fbx")
    if not sources:
        raise RuntimeError(f"No FBX files were found under {root}.")

    csv_root = (metadata_root or root).expanduser().resolve()
    metadata_path = csv_root / "metadata.csv"
    parameter_path = csv_root / "mixamo_api_parameters.csv"
    checksum_path = csv_root / "SHA256SUMS_animation.csv"
    static_path = csv_root / "static_clips.csv"
    metadata = read_csv(metadata_path) if metadata_path.is_file() else []
    parameters = read_csv(parameter_path) if parameter_path.is_file() else []
    checksums = read_csv(checksum_path) if checksum_path.is_file() else []
    static_rows = read_csv(static_path) if static_path.is_file() else []
    if not metadata and parameters:
        raise RuntimeError("metadata.csv is required to match Mixamo parameter rows to FBX files.")

    parameters_by_id: dict[str, dict[str, str]] = {}
    for row in parameters:
        motion_id = (row.get("motion_id") or "").strip().lower()
        if not motion_id:
            continue
        if motion_id in parameters_by_id:
            raise RuntimeError(f"Duplicate motion_id in parameter CSV: {motion_id}")
        parameters_by_id[motion_id] = row

    static_rows_by_path: dict[str, dict[str, str]] = {}
    for row in static_rows:
        key = (row.get("file") or "").replace("\\", "/").strip().lstrip("./")
        if key:
            if key in static_rows_by_path:
                raise RuntimeError(f"Duplicate static-clip path: {key!r}")
            static_rows_by_path[key] = row

    sources_by_name: dict[str, list[Path]] = {}
    for source_path in sources:
        sources_by_name.setdefault(source_path.name, []).append(source_path)

    metadata_by_source: dict[Path, dict[str, str]] = {}
    for row in metadata:
        relative_file = (row.get("file") or "").replace("\\", "/").strip()
        if not relative_file:
            continue
        suffix_matches = []
        basename_matches = []
        for path in sources:
            relative_path = path.relative_to(root).as_posix()
            if relative_path == relative_file or relative_path.endswith("/" + relative_file):
                suffix_matches.append(path)
            elif path.name == PurePosixPath(relative_file).name:
                basename_matches.append(path)
        matches = suffix_matches or basename_matches
        if len(matches) > 1:
            raise RuntimeError(
                f"CSV path {relative_file!r} matches multiple selected FBX files; "
                "select a narrower source folder or FBX set.")
        if matches:
            source = matches[0]
            if source in metadata_by_source:
                raise RuntimeError(f"Multiple metadata rows match {source.name}.")
            metadata_by_source[source] = row

    checksum_by_key: dict[str, dict[str, str]] = {}
    for row in checksums:
        key = (row.get("path") or "").replace("\\", "/").strip().lstrip("./")
        if key:
            if key in checksum_by_key:
                raise RuntimeError(f"Duplicate checksum path: {key!r}")
            checksum_by_key[key] = row

    entries: list[dict[str, Any]] = []
    used_ids: set[str] = set()
    used_paths: set[str] = set()
    categorized_count = 0
    metadata_matched = 0
    for source_path in sources:
        check_cancel_requested(cancel_file)
        relative_path = source_path.relative_to(root).as_posix()
        if relative_path in used_paths:
            raise RuntimeError(f"Duplicate FBX source path: {relative_path}")
        used_paths.add(relative_path)
        metadata_row = metadata_by_source.get(source_path)
        raw_id = (metadata_row.get("motion_id") or "").strip() if metadata_row else ""
        if raw_id:
            try:
                motion_id = str(uuid.UUID(raw_id)).lower()
            except ValueError as exc:
                raise RuntimeError(f"Invalid motion_id in metadata.csv: {raw_id!r}") from exc
        else:
            motion_id = str(uuid.uuid5(
                uuid.NAMESPACE_URL, f"mini-mbm-fbx:{relative_path.casefold()}"))
        if motion_id in used_ids:
            raise RuntimeError(f"Multiple FBX files resolve to catalog ID {motion_id}.")
        used_ids.add(motion_id)

        parameter_row = parameters_by_id.get(motion_id) if metadata_row else None
        checksum_key = ((metadata_row.get("file") or "").replace("\\", "/").strip()
                        if metadata_row else relative_path)
        matched_checksum_key = checksum_key if checksum_key in checksum_by_key else relative_path
        checksum_row = checksum_by_key.get(matched_checksum_key)
        if not checksum_row:
            suffix_matches = [key for key in checksum_by_key
                              if relative_path == key or relative_path.endswith("/" + key)]
            if suffix_matches:
                longest = max(len(key) for key in suffix_matches)
                best_matches = [key for key in suffix_matches if len(key) == longest]
                if len(best_matches) > 1:
                    raise RuntimeError(
                        f"Checksum paths are ambiguous for {source_path.name}; use a narrower source folder.")
                matched_checksum_key = best_matches[0]
                checksum_row = checksum_by_key[matched_checksum_key]
        if checksum_row and "/" not in matched_checksum_key and \
                len(sources_by_name.get(source_path.name, [])) > 1:
            raise RuntimeError(
                f"Checksum filename {source_path.name!r} matches multiple FBX files; use full paths in the CSV.")
        source_size = source_path.stat().st_size
        if source_size <= 0:
            raise RuntimeError(f"FBX file is empty: {source_path}")
        if checksum_row:
            expected_size = parse_integer(checksum_row.get("size_bytes", ""),
                                          f"size_bytes for {source_path.name}", 1)
            if expected_size != source_size:
                raise RuntimeError(f"FBX size mismatch for {source_path.name}.")
            source_sha = (checksum_row.get("sha256") or "").lower()
            if not re.fullmatch(r"[0-9a-f]{64}", source_sha):
                raise RuntimeError(f"Invalid SHA-256 for {source_path.name}.")
            if verify_sha256 and sha256_file(source_path) != source_sha:
                raise RuntimeError(f"FBX SHA-256 mismatch for {source_path.name}.")
        else:
            source_sha = sha256_file(source_path)

        parameter_defaults: list[dict[str, Any]] = []
        mixamo_options = {"modelId": 0, "mirror": False, "trim": [0.0, 1.0],
                          "inplace": False, "armSpace": 0.0}
        supports_inplace = False
        loopable = False
        duration = 0.0
        default_frame_length = 0
        api_status = "local"
        product_category = ""
        name = source_path.stem
        description = name
        category = ""
        if metadata_row:
            metadata_matched += 1
            name = (metadata_row.get("prompt") or metadata_row.get("name") or name).strip()
            description = (metadata_row.get("description") or name).strip()
            frame_count = parse_integer(metadata_row.get("frames", "1") or "1",
                                        f"frames for {source_path.name}", 1)
        else:
            frame_count = 1
        if parameter_row:
            name = (parameter_row.get("name") or name).strip()
            description = (parameter_row.get("english_description") or description).strip()
            category = (parameter_row.get("category") or "").strip()
            api_status = (parameter_row.get("api_status") or "local").strip() or "local"
            supports_inplace = parse_bool(parameter_row.get("supports_inplace", "false"),
                                          f"supports_inplace for {motion_id}")
            loopable = parse_bool(parameter_row.get("loopable", "false"),
                                  f"loopable for {motion_id}")
            duration = parse_number(parameter_row.get("duration", "0") or "0",
                                    f"duration for {motion_id}", 0.0)
            default_frame_length = parse_integer(
                parameter_row.get("default_frame_length", "0") or "0",
                f"default_frame_length for {motion_id}")
            product_category = (parameter_row.get("product_category") or "").strip()
            names = parse_json(parameter_row.get("parameter_names", "[]") or "[]",
                               f"parameter_names for {motion_id}")
            defaults = parse_json(parameter_row.get("parameter_defaults", "[]") or "[]",
                                  f"parameter_defaults for {motion_id}")
            if not isinstance(names, list) or not isinstance(defaults, list) or len(names) != len(defaults):
                raise RuntimeError(f"Malformed parameter names/defaults for {motion_id}.")
            for parameter_name, pair in zip(names, defaults):
                if not isinstance(parameter_name, str) or not isinstance(pair, list) or \
                        len(pair) != 2 or pair[0] != parameter_name or \
                        isinstance(pair[1], bool) or not isinstance(pair[1], (int, float)) or \
                        not math.isfinite(float(pair[1])):
                    raise RuntimeError(f"Malformed parameter default for {motion_id}.")
                parameter_defaults.append({"name": parameter_name, "default": float(pair[1])})
            gms_text = parameter_row.get("gms_hash_json", "") or "{}"
            gms_data = parse_json(gms_text, f"gms_hash_json for {motion_id}")
            if isinstance(gms_data, dict):
                trim = gms_data.get("trim", [0.0, 1.0])
                model_id = gms_data.get("model-id", 0)
                arm_space = gms_data.get("arm-space", 0)
                if isinstance(model_id, bool) or not isinstance(model_id, int) or model_id < 0 or \
                        not isinstance(gms_data.get("mirror", False), bool) or \
                        not isinstance(gms_data.get("inplace", False), bool) or \
                        isinstance(arm_space, bool) or not isinstance(arm_space, (int, float)) or \
                        not math.isfinite(float(arm_space)) or not isinstance(trim, list) or \
                        len(trim) != 2 or any(isinstance(value, bool) or \
                        not isinstance(value, (int, float)) or \
                        not math.isfinite(float(value)) for value in trim):
                    raise RuntimeError(f"Malformed Mixamo options for {motion_id}.")
                mixamo_options = {
                    "modelId": model_id,
                    "mirror": gms_data.get("mirror", False),
                    "trim": [float(trim[0]), float(trim[1])],
                    "inplace": gms_data.get("inplace", False),
                    "armSpace": float(arm_space),
                }
        static_matches = [
            (key, row) for key, row in static_rows_by_path.items()
            if relative_path == key or relative_path.endswith("/" + key)
        ]
        if len(static_matches) > 1:
            raise RuntimeError(f"Static-pose paths are ambiguous for {source_path.name}.")
        static_row = static_matches[0][1] if static_matches else None
        if static_matches and "/" not in static_matches[0][0] and \
                len(sources_by_name.get(source_path.name, [])) > 1:
            raise RuntimeError(
                f"Static-pose filename {source_path.name!r} matches multiple FBX files; use full paths in the CSV.")
        entry: dict[str, Any] = {
            "id": motion_id,
            "name": name or source_path.stem,
            "description": description or name or source_path.stem,
            "category": category,
            "kind": "static_pose" if static_row else "motion",
            "sourceRelativePath": relative_path,
            "sourceSizeBytes": source_size,
            "sourceSha256": source_sha,
            "payloadFile": f"payload/{motion_id}.skeletal.lua",
            "indexedFrames": frame_count,
            "apiStatus": api_status,
            "supportsInplace": supports_inplace,
            "loopable": loopable,
            "catalogDurationSeconds": duration,
            "defaultFrameLength": default_frame_length,
            "parameterCount": len(parameter_defaults),
            "parameterDefaults": parameter_defaults,
            "mixamoOptions": mixamo_options,
            "productCategory": product_category,
        }
        if static_row:
            curve_count = parse_integer(static_row.get("num_curves", "0") or "0",
                                        f"static curves for {source_path.name}")
            moving_count = parse_integer(
                static_row.get("moving_curves", "0") or "0",
                f"static moving curves for {source_path.name}")
            if moving_count > curve_count:
                raise RuntimeError(f"Static moving-curve count exceeds total curves for {source_path.name}.")
            entry["staticInfo"] = {
                "frames": parse_integer(static_row.get("frames", "1") or "1",
                                         f"static frames for {source_path.name}", 1),
                "curveCount": curve_count,
                "movingCurveCount": moving_count,
                "maxRange": parse_number(static_row.get("max_range", "0") or "0",
                                         f"static max range for {source_path.name}", 0.0),
                "reason": (static_row.get("reason") or "").strip(),
            }
        if category:
            categorized_count += 1
        entries.append(entry)

    entries.sort(key=lambda entry: (
        entry["kind"], entry["category"].casefold(), entry["name"].casefold(),
        entry["description"].casefold(), entry["id"],
    ))
    index_source_clip_names(entries, root, status_file, cancel_file)
    motion_count = sum(1 for entry in entries if entry["kind"] == "motion")
    static_count = len(entries) - motion_count
    data = {
        "schema": SCHEMA,
        "sourcePackage": root.name or "local-fbx",
        "sourceRoot": str(root),
        "sourceFileCount": len(entries),
        "totals": {
            "entryCount": len(entries), "motionCount": motion_count,
            "staticPoseCount": static_count, "categorizedCount": categorized_count,
            "uncategorizedCount": len(entries) - categorized_count,
        },
        "entries": entries,
    }
    if not entries:
        raise RuntimeError("No catalog entries were created from the selected FBX files.")
    return data, {
        "metadataMatched": metadata_matched,
        "metadataCsv": metadata_path.is_file(),
        "parametersCsv": parameter_path.is_file(),
        "checksumCsv": checksum_path.is_file(),
        "staticCsv": static_path.is_file(),
    }


def lua_quote(value: str) -> str:
    escaped = (value.replace("\\", "\\\\").replace('"', '\\"')
               .replace("\r", "\\r").replace("\n", "\\n").replace("\t", "\\t"))
    return f'"{escaped}"'


def as_lua(value: Any, indent: int = 0) -> str:
    pad = " " * indent
    child_pad = " " * (indent + 2)
    if value is None:
        return "nil"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        if not math.isfinite(value):
            raise RuntimeError("Cannot serialize a non-finite catalog value.")
        return f"{value:.9g}"
    if isinstance(value, str):
        return lua_quote(value)
    if isinstance(value, list):
        lines = ["{"]
        for item in value:
            lines.append(f"{child_pad}{as_lua(item, indent + 2)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    if isinstance(value, dict):
        lines = ["{"]
        for key, item in value.items():
            key_text = key if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", str(key)) else f"[{lua_quote(str(key))}]"
            lines.append(f"{child_pad}{key_text} = {as_lua(item, indent + 2)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    raise RuntimeError(f"Unsupported catalog value type: {type(value).__name__}")


def write_lua_atomic(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    with temporary.open("w", encoding="utf-8", newline="\n") as output:
        output.write("return ")
        output.write(as_lua(data))
        output.write("\n")
        output.flush()
        os.fsync(output.fileno())
    os.replace(temporary, path)


def write_status(path: str, value: str) -> None:
    if not path:
        return
    status_path = Path(path)
    status_path.parent.mkdir(parents=True, exist_ok=True)
    temporary = status_path.with_name(f".{status_path.name}.tmp.{os.getpid()}")
    with temporary.open("w", encoding="utf-8", newline="\n") as output:
        output.write(value.replace("\r", " ").replace("\n", " "))
        output.write("\n")
        output.flush()
        os.fsync(output.fileno())
    os.replace(temporary, status_path)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    if argv is None and "--" in sys.argv:
        argv = sys.argv[sys.argv.index("--") + 1:]
    parser = argparse.ArgumentParser(description=__doc__)
    root_group = parser.add_mutually_exclusive_group(required=True)
    root_group.add_argument("--package-root",
                            help="Complete package folder containing the CSVs and split FBX folders.")
    root_group.add_argument("--source-root",
                            help="FBX folder for a custom or partial catalog.")
    parser.add_argument("--metadata-root",
                        help="Optional folder containing metadata.csv and companion CSV files.")
    parser.add_argument("--fbx-file", action="append", default=[],
                        help="Include one FBX file from --source-root; repeat for multiple files.")
    parser.add_argument("--output", required=True,
                        help="Destination Lua catalog path; payloads remain in a separate folder.")
    parser.add_argument("--status-file", default="",
                        help="Optional one-line status output for editor integration.")
    parser.add_argument("--cancel-file", default="",
                        help="Optional cancellation marker checked while catalog entries are built.")
    parser.add_argument("--verify-sha256", action="store_true",
                        help="Read every FBX and verify its hash against the package checksum index.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    output_path = Path(args.output).expanduser().resolve()
    try:
        if args.package_root:
            if args.metadata_root or args.fbx_file:
                raise RuntimeError("Use --package-root alone for a complete package catalog.")
            package_root = Path(args.package_root)
            if not package_root.is_dir():
                raise RuntimeError(f"Package root does not exist: {package_root}")
            data = build_catalog(package_root, args.verify_sha256,
                                 args.cancel_file, args.status_file)
            build_info = {
                "metadataMatched": data["totals"]["entryCount"],
                "metadataCsv": True,
                "parametersCsv": True,
                "checksumCsv": True,
                "staticCsv": True,
            }
        else:
            data, build_info = build_custom_catalog(
                Path(args.source_root),
                Path(args.metadata_root) if args.metadata_root else None,
                [Path(path) for path in args.fbx_file],
                args.verify_sha256,
                args.cancel_file,
                args.status_file,
            )
        check_cancel_requested(args.cancel_file)
        write_lua_atomic(output_path, data)
        totals = data["totals"]
        write_status(args.status_file,
                     f"ok\t{totals['entryCount']}\t{totals['motionCount']}\t"
                     f"{totals['staticPoseCount']}\t{totals['categorizedCount']}\t"
                     f"{build_info['metadataMatched']}\t"
                     f"{int(build_info['metadataCsv'])}\t{int(build_info['parametersCsv'])}\t"
                     f"{int(build_info['checksumCsv'])}\t{int(build_info['staticCsv'])}")
        print(
            f"catalog written: {output_path} entries={totals['entryCount']} "
            f"motions={totals['motionCount']} static_poses={totals['staticPoseCount']} "
            f"categorized={totals['categorizedCount']} "
            f"metadata_matched={build_info['metadataMatched']} "
            f"sha256_verified={args.verify_sha256}"
        )
        return 0
    except Exception as exc:
        error = str(exc).replace("\t", " ")
        status = "canceled" if error.startswith("Catalog generation canceled") else "error"
        write_status(args.status_file, f"{status}\t{error}")
        raise


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        sys.stderr.write(f"Catalog generation failed: {exc}\n")
        raise SystemExit(1)
