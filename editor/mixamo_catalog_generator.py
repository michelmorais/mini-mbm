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
import json
import math
import os
from pathlib import Path, PurePosixPath
import re
import sys
from typing import Any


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


def build_catalog(package_root: Path, verify_sha256: bool) -> dict[str, Any]:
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
    motion_count = sum(1 for entry in entries if entry["kind"] == "motion")
    static_count = len(entries) - motion_count
    return {
        "schema": SCHEMA,
        "sourcePackage": root.name,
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


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package-root", required=True,
                        help="Root folder containing the package CSVs and split FBX folders.")
    parser.add_argument("--output", required=True,
                        help="Destination Lua catalog path; payloads remain in a separate folder.")
    parser.add_argument("--verify-sha256", action="store_true",
                        help="Read every FBX and verify its hash against the package checksum index.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    package_root = Path(args.package_root)
    if not package_root.is_dir():
        raise RuntimeError(f"Package root does not exist: {package_root}")
    output_path = Path(args.output).expanduser().resolve()
    data = build_catalog(package_root, args.verify_sha256)
    write_lua_atomic(output_path, data)
    totals = data["totals"]
    print(
        f"catalog written: {output_path} entries={totals['entryCount']} "
        f"motions={totals['motionCount']} static_poses={totals['staticPoseCount']} "
        f"categorized={totals['categorizedCount']} sha256_verified={args.verify_sha256}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        sys.stderr.write(f"Catalog generation failed: {exc}\n")
        raise SystemExit(1)
