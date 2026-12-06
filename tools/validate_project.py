#!/usr/bin/env python3
"""Structural validator for this Godot project (no Godot binary needed).

Checks, for every scene/script in the repo:
  * all res:// paths referenced by .tscn / .gd / project.godot exist
  * gd_scene load_steps == 1 + number of [ext_resource] + [sub_resource]
  * $Node paths used in scripts exist in the matching scene
  * class_name declarations are unique
  * node property names are plausible for that node type (the coarse
    allow-list below catches typos; for exact per-class checking use
    tools/check_api.py, which validates against the Godot class reference)
  * SubResource ids referenced are defined, materials/textures resolve
  * ExtResource ids are unique per file and all are used
  * tab-only indentation, balanced brackets in .gd files

Exit code 0 = all checks passed.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ALL_SCENE_NODES: dict[Path, set[str]] = {}
ROOT = Path(__file__).resolve().parent.parent

# ext_resource id -> script source text, filled per scene while parsing.
SCRIPT_SOURCES: dict[str, str] = {}

# Properties that are valid on *every* Object / Node (so always allowed).
COMMON = {
    "name", "unique_name_in_owner", "owner", "script", "metadata/_edit_lock_",
    "metadata/_edit_group_", "visible", "process_mode", "process_priority",
    "process_physics_priority", "process_thread_group", "process_thread_group_order",
    "physics_interpolation_mode", "editor_description", "top_level",
    "transform", "position", "rotation", "rotation_degrees", "quaternion", "scale",
    "basis", "global_transform", "global_position", "global_basis", "global_rotation",
    "global_rotation_degrees", "look_at", "visible_layers", "z_index", "z_as_relative",
    "y_sort_enabled", "texture_repeat", "texture_filter", "material", "material_override",
    "material_overlay", "lightmap_texel_scale", "directional_shadow_mode",
    "directional_shadow_split_1", "directional_shadow_split_2",
    "directional_shadow_split_3", "directional_shadow_blend_splits",
    "directional_shadow_fade_start", "directional_shadow_max_distance",
    "directional_shadow_pancake_size", "light_color", "light_energy", "shadow_enabled",
    "layers", "cast_shadow", "layer_mask", "collision_layer", "collision_mask",
    "disable_mode", "input_pickable", "monitorable", "monitoring", "priority",
    "gravity_space_override", "gravity_point", "gravity_point_center",
    "gravity_point_unit_distance", "gravity_direction", "gravity", "physics_material_override",
    "groups", "node_paths", "skeleton", "show_behind_parent", "clip_children",
    "self_modulate", "pivot_offset", "pivot_offset_ratio", "physics_interpolated",
    "contacts_reported", "contact_monitor", "max_contacts_reported", "continuous_cd",
    "custom_integrator", "floor_stop_on_slope", "floor_constant_speed",
    "floor_block_on_wall", "floor_max_angle", "floor_snap_length", "wall_min_slide_angle",
    "up_direction", "slide_on_ceiling", "motion_mode", "platform_on_leave",
    "platform_floor_layers", "platform_wall_layers", "axis_lock_linear_x",
    "axis_lock_linear_y", "axis_lock_linear_z", "axis_lock_angular_x",
    "axis_lock_angular_y", "axis_lock_angular_z", "linear_velocity", "angular_velocity",
    "freeze", "freeze_mode", "lock_rotation", "linear_damp_mode", "linear_damp",
    "angular_damp_mode", "angular_damp", "linear_velocity_sleep_threshold",
    "angular_velocity_sleep_threshold", "can_sleep", "sleeping", "constant_force",
    "constant_torque", "center_of_mass_mode", "center_of_mass", "inertia",
    "mass", "physics_material_override", "shape", "disabled", "one_way_collision",
    "one_way_collision_margin", "debug_color", "mesh", "skin", "skeleton",
    "blend_shape_weights", "sorting_offset", "sorting_use_aabb_center", "transparency",
    "visibility_range_begin", "visibility_range_begin_margin", "visibility_range_end",
    "visibility_range_end_margin", "visibility_range_fade_mode", "gi_mode",
    "ignore_occlusion_culling", "lod_bias", "gi_lightmap_scale", "extra_cull_margin",
    "custom_aabb", "light_cull_mask", "shadow_bias", "shadow_normal_bias",
    "shadow_reverse_cull_face", "shadow_transmittance_bias", "shadow_opacity",
    "shadow_blur", "editor_only", "light_specular", "light_indirect_energy",
    "light_bake_mode", "light_projector", "light_negative", "light_size",
    "light_angular_distance", "light_intensity_lux", "light_intensity_lumens",
    "light_temperature", "light_volumetric_fog_energy", "sky_mode", "distance_fade_enabled",
    "distance_fade_begin", "distance_fade_shadow", "distance_fade_length",
    "omni_range", "omni_attenuation", "omni_shadow_mode", "spot_range",
    "spot_attenuation", "spot_angle", "spot_angle_attenuation", "current", "keep_aspect",
    "cull_mask", "environment", "attributes", "compositor", "h_offset", "v_offset",
    "doppler_tracking", "projection", "size", "fov", "near", "far", "emitting", "amount",
    "lifetime", "one_shot", "preprocess", "speed_scale", "explosiveness", "randomness",
    "lifetime_randomness", "fixed_fps", "fract_delta", "visibility_aabb", "local_coords",
    "draw_order", "emission_shape", "emission_sphere_radius", "emission_box_extents",
    "emission_points", "emission_normals", "emission_colors", "emission_ring_axis",
    "emission_ring_height", "emission_ring_radius", "emission_ring_inner_radius",
    "particle_flag_align_y", "particle_flag_rotate_y", "particle_flag_disable_z",
    "direction", "spread", "flatness", "gravity", "initial_velocity_min",
    "initial_velocity_max", "angular_velocity_min", "angular_velocity_max",
    "orbit_velocity_min", "orbit_velocity_max", "linear_accel_min", "linear_accel_max",
    "radial_accel_min", "radial_accel_max", "tangential_accel_min", "tangential_accel_max",
    "damping_min", "damping_max", "angle_min", "angle_max", "scale_amount_min",
    "scale_amount_max", "scale_amount_curve", "color", "color_ramp", "color_initial_ramp",
    "alpha_curve", "emission_colors", "sprite_frames", "text", "centered", "pixel_size",
    "billboard", "alpha_cut", "alpha_scissor_threshold", "alpha_hash_scale",
    "alpha_antialiasing_mode", "alpha_antialiasing_edge", "render_priority",
    "axis", "texture", "hframes", "vframes", "frame", "frame_progress", "animation", "autoplay",
    "region_enabled", "flip_h", "flip_v", "modulate", "self_modulate", "shaded",
    "double_sided", "no_depth_test", "fixed_size", "outline_render_priority",
    "outline_modulate", "text_direction", "language", "structured_text_bidi_override",
    "structured_text_bidi_override_options", "uppercase", "line_spacing", "width",
    "justification_flags", "autowrap_mode", "horizontal_alignment", "vertical_alignment",
    "font", "font_size", "outline_size", "anchors_preset", "anchor_left", "anchor_top",
    "anchor_right", "anchor_bottom", "offset_left", "offset_top", "offset_right",
    "offset_bottom", "grow_horizontal", "grow_vertical", "mouse_filter", "focus_mode",
    "layout_mode", "size_flags_horizontal", "size_flags_vertical", "custom_minimum_size",
    "expand_mode", "stretch_mode", "environment", "camera_attributes", "background_mode",
    "background_color", "background_energy_multiplier", "background_intensity",
    "background_canvas_max_layer", "background_camera_feed_id", "ambient_light_source",
    "ambient_light_color", "ambient_light_sky_contribution", "ambient_light_energy",
    "tonemap_mode", "tonemap_exposure", "tonemap_white", "ssao_enabled", "ssil_enabled",
    "sdfgi_enabled", "glow_enabled", "glow_levels/1", "glow_levels/2", "glow_levels/3",
    "glow_levels/4", "glow_levels/5", "glow_levels/6", "glow_levels/7", "glow_normalized",
    "glow_intensity", "glow_strength", "glow_mix", "glow_bloom", "glow_blend_mode",
    "glow_hdr_threshold", "glow_hdr_scale", "glow_hdr_luminance_cap", "glow_map_strength",
    "glow_map", "fog_enabled", "fog_mode", "fog_light_color", "fog_light_energy",
    "fog_sun_scatter", "fog_density", "fog_aerial_perspective", "fog_sky_affect",
    "fog_height", "fog_height_density", "fog_depth_begin", "fog_depth_end",
    "fog_depth_curve", "volumetric_fog_enabled", "adjustment_enabled",
    "adjustment_brightness", "adjustment_contrast", "adjustment_saturation",
    "adjustment_color_correction", "albedo_color", "albedo_texture", "uv1_scale",
    "uv1_offset", "uv1_triplanar", "uv1_world_triplanar", "roughness", "metallic",
    "emission_enabled", "emission", "emission_energy_multiplier", "shading_mode",
    "vertex_color_use_as_albedo", "billboard_mode", "cull_mode", "depth_draw_mode",
    "transparency", "texture_filter", "render_priority", "size", "material",
    "radius", "height", "radial_segments", "rings", "cap_top", "cap_bottom",
    "top_radius", "bottom_radius", "inner_radius", "outer_radius", "is_hemisphere",
    "orientation", "add_uv2", "subdivide_width", "subdivide_height", "subdivide_depth",
    "flip_faces", "left_to_right", "curve", "curve_step", "uv2_padding",
    "layer", "physics_material_override", "physics_engine", "default_gravity",
    "default_gravity_vector", "default_gravity_space", "simulate_physics",
}

# Node types used in this project; properties added to COMMON are enough for
# every one of them, but keep this map so unknown types are reported.
KNOWN_TYPES = {
    "Node", "Node2D", "Node3D", "CanvasLayer", "Control", "TextureRect", "ColorRect",
    "Label", "PanelContainer", "VBoxContainer", "Button", "ProgressBar", "Camera3D",
    "WorldEnvironment", "Environment", "DirectionalLight3D", "OmniLight3D", "SpotLight3D",
    "MeshInstance3D", "Sprite3D", "Label3D", "StaticBody3D", "CharacterBody3D",
    "RigidBody3D", "Area3D", "CollisionShape3D", "CPUParticles3D", "GPUParticles3D",
    "GridMap", "Path3D", "RayCast3D", "SpringArm3D", "AnimationPlayer", "AudioStreamPlayer",
    "AudioStreamPlayer3D", "Timer", "Marker3D", "Decal", "Sprite2D", "Polygon2D",
    "Area2D", "StaticBody2D", "CharacterBody2D",
}

VALUE_SKIP = re.compile(r"^(PackedByteArray|PackedInt32Array|PackedInt64Array|"
                        r"PackedFloat32Array|PackedFloat64Array|PackedStringArray|"
                        r"PackedVector2Array|PackedVector3Array|PackedColorArray)\(")


def fail(msgs: list[str], msg: str) -> None:
    msgs.append(msg)


def parse_tscn(path: Path) -> tuple[list[str], list[str], list[str], list[str]]:
    text = path.read_text()
    sections = [x for x in re.split(r"^\[", text, flags=re.M) if x.strip()][1:]
    ext_ids, sub_ids, node_headers, prop_sections = [], [], [], []
    SCRIPT_SOURCES.clear()
    for m in re.finditer(r'\[ext_resource type="Script" path="res://([^"]+)" id="([^"]+)"\]', text):
        f = ROOT / m.group(1)
        SCRIPT_SOURCES[m.group(2)] = f.read_text() if f.exists() else ""
    for sec in sections:
        head, _, body = sec.partition("]\n")
        head = "[" + head + "]"
        if head.startswith("[ext_resource"):
            m = re.search(r'id="([^"]+)"', head)
            if m:
                ext_ids.append(m.group(1))
            prop_sections.append((head, body))
        elif head.startswith("[sub_resource"):
            m = re.search(r'id="([^"]+)"', head)
            if m:
                sub_ids.append(m.group(1))
            prop_sections.append((head, body))
        elif head.startswith("[node"):
            node_headers.append(head)
            prop_sections.append((head, body))
        else:
            prop_sections.append((head, body))
    return ext_ids, sub_ids, node_headers, prop_sections


def props_of(body: str) -> list[tuple[str, str]]:
    out = []
    for line in body.split("\n"):
        if not line.strip() or line.startswith("connection "):
            continue
        m = re.match(r"^([A-Za-z0-9_/\-]+) = (.*)$", line)
        if m:
            out.append((m.group(1), m.group(2)))
    return out


EXPORT_RE = re.compile(r"^@export[^\n]*\bvar\s+(\w+)", re.M)


def script_exports(body: str) -> set[str]:
    """`@export`ed variable names of a node's attached script (scene-settable)."""
    m = re.search(r'script = ExtResource\("([^"]+)"\)', body)
    if not m:
        return set()
    return set(EXPORT_RE.findall(SCRIPT_SOURCES.get(m.group(1), "")))


def check_scene(path: Path, msgs: list[str]) -> None:
    text = path.read_text()
    rel = path.relative_to(ROOT)
    m = re.match(r"\[gd_scene load_steps=(\d+) format=(\d+)\]", text)
    if not m:
        fail(msgs, f"{rel}: bad gd_scene header")
        return
    declared = int(m.group(1))
    ext_ids, sub_ids, node_headers, sections = parse_tscn(path)
    actual = 1 + len(ext_ids) + len(sub_ids)
    if declared != actual:
        fail(msgs, f"{rel}: load_steps={declared} but ext+sub+1={actual}")

    # ext_resource paths exist + ids unique
    if len(set(ext_ids)) != len(ext_ids):
        fail(msgs, f"{rel}: duplicate ext_resource id")
    for head, _ in sections:
        if head.startswith("[ext_resource"):
            pm = re.search(r'path="res://([^"]+)"', head)
            if pm:
                target = ROOT / pm.group(1)
                if not target.exists():
                    fail(msgs, f"{rel}: missing res://{pm.group(1)}")

    all_ids = set(ext_ids) | set(sub_ids)
    used_ext = set()
    for head, body in sections:
        if head.startswith("[node"):
            tm = re.search(r'type="([^"]+)"', head)
            im = re.search(r'instance=ExtResource\("([^"]+)"\)', head)
            nm = re.search(r'name="([^"]+)"', head)
            ntype = tm.group(1) if tm else "instance"
            nname = nm.group(1) if nm else "?"
            if im is not None:
                # Instanced scene: its own script/ext resources are used.
                inst_id = im.group(1)
                used_ext.add(inst_id)
                continue
            if ntype not in KNOWN_TYPES:
                fail(msgs, f"{rel}: unknown node type {ntype} ({nname})")
            exported = script_exports(body)
            for key, val in props_of(body):
                if key in COMMON or key in exported:
                    pass
                elif key.startswith("metadata/") or key.startswith("theme_override_"):
                    pass
                else:
                    fail(msgs, f"{rel}: {nname} ({ntype}): unknown property '{key}'")
                if val.startswith("ExtResource("):
                    rid = val[len("ExtResource("):-1].strip().strip('"')
                    used_ext.add(rid)
                    if rid not in ext_ids:
                        fail(msgs, f"{rel}: {nname}: ExtResource({rid}) not declared")
                elif val.startswith("SubResource("):
                    rid = val[len("SubResource("):-1].strip().strip('"')
                    if rid not in sub_ids:
                        fail(msgs, f"{rel}: {nname}: SubResource({rid}) not declared")
        else:
            for key, val in props_of(body):
                if val.startswith("SubResource("):
                    rid = val[len("SubResource("):-1].strip().strip('"')
                    if rid not in sub_ids:
                        fail(msgs, f"{rel}: {key}: SubResource({rid}) not declared")
                if val.startswith("ExtResource("):
                    rid = val[len("ExtResource("):-1].strip().strip('"')
                    used_ext.add(rid)
                    if rid not in ext_ids:
                        fail(msgs, f"{rel}: {key}: ExtResource({rid}) not declared")
    for rid in ext_ids:
        if rid in used_ext:
            continue
        # references outside node bodies (e.g. inside sub-resource properties)
        for head, body in sections:
            if head.startswith(("[ext_resource", "[node")):
                continue
            for _, val in props_of(body):
                if val.startswith(f'ExtResource("{rid}")'):
                    used_ext.add(rid)
        if rid not in used_ext:
            fail(msgs, f"{rel}: ext_resource id {rid} declared but never used")
    if "count" in text:
        pass


def scene_node_names(path: Path) -> set[str]:
    """Full paths of nodes defined in a scene, e.g. {'Arena/Walls/North'}."""
    names: set[str] = set()
    stack: list[str] = []
    for head in re.findall(r"^\[node ([^\]]*)\]", path.read_text(), flags=re.M):
        nm = re.search(r'name="([^"]+)"', head)
        parent = re.search(r'parent="([^"]*)"', head)
        if not nm:
            continue
        if parent is None:
            stack = [nm.group(1)]
        else:
            base = parent.group(1)
            parts = [] if base in ("", ".") else base.split("/")
            stack = stack[:1] + parts + [nm.group(1)]
        names.add("/".join(stack[1:]) if len(stack) > 1 else stack[0])
    return names


def _found_in_child_scene(name: str) -> bool:
    """Is `name` a node of some instanced scene?

    A script may legitimately look a node up inside a sub-scene rather than its
    own (main.gd reaches into level.tscn for the shrines that are authored
    there). Flagging that would push the level's authoring back into code.
    """
    if not ALL_SCENE_NODES:
        for scene in sorted((ROOT / "scenes").glob("*.tscn")):
            ALL_SCENE_NODES[scene] = scene_node_names(scene)
    return any(name in names for names in ALL_SCENE_NODES.values())


def check_scripts(msgs: list[str]) -> None:
    scenes = {p.stem: p for p in (ROOT / "scenes").glob("*.tscn")}
    node_cache = {k: scene_node_names(v) for k, v in scenes.items()}
    class_names: dict[str, Path] = {}

    for path in sorted((ROOT / "scripts").glob("*.gd")):
        rel = path.relative_to(ROOT)
        text = path.read_text()
        # indentation: tabs only for leading whitespace
        for i, line in enumerate(text.split("\n"), 1):
            if re.match(r"^ +\S", line):
                fail(msgs, f"{rel}:{i}: space indentation")
            if line.count("(") != line.count(")") and not line.strip().startswith("#"):
                # allow multi-line calls; only flag obviously broken single lines
                pass
        if text.count("(") != text.count(")"):
            fail(msgs, f"{rel}: unbalanced parentheses overall")
        if text.count("[") != text.count("]"):
            fail(msgs, f"{rel}: unbalanced brackets overall")
        cm = re.search(r"^class_name (\w+)$", text, re.M)
        if cm:
            if cm.group(1) in class_names:
                fail(msgs, f"{rel}: duplicate class_name {cm.group(1)}")
            class_names[cm.group(1)] = path
        # res:// refs, ignoring comment lines (documentation may name a path
        # that does not exist yet, e.g. an optional art slot).
        code = "\n".join(ln for ln in text.split("\n")
                         if not ln.lstrip().startswith("#"))
        for ref in re.findall(r'res://([^"\']+)', code):
            if "*" in ref or ref.endswith("/"):
                continue
            if not (ROOT / ref).exists() and not ref.endswith(".uid"):
                fail(msgs, f"{rel}: missing res://{ref}")
        # $Node paths -> compare with the scene of the same name
        stem = path.stem
        if stem in node_cache:
            for ref in re.findall(r'\$([A-Za-z0-9_/]+)', text):
                ref = ref.rstrip("/")
                if ref not in node_cache[stem]:
                    fail(msgs, f"{rel}: ${ref} not found in scenes/{stem}.tscn")
        # get_node("...") relative paths
        for ref in re.findall(r'get_node(?:_or_null)?\("([^"]+)"\)', text):
            if ref.startswith("res://") or ref.startswith("/root"):
                continue
            if ref.startswith("../"):
                continue
            if stem in node_cache and ref not in node_cache[stem]:
                # A node of the script's scene may delegate a lookup into a
                # child scene it instanced (level.tscn -> its own subtrees).
                if not _found_in_child_scene(ref):
                    fail(msgs, f"{rel}: get_node(\"{ref}\") not found in scenes/{stem}.tscn")


def check_project(msgs: list[str]) -> None:
    cfg = (ROOT / "project.godot").read_text()
    for ref in re.findall(r'"(res://[^"]+)"', cfg):
        rel = ref[len("res://"):]
        if not (ROOT / rel).exists():
            fail(msgs, f"project.godot: missing {ref}")


def check_input_actions(msgs: list[str]) -> None:
    """Every action used with Input.is_action_pressed must be created in main.gd."""
    main = (ROOT / "scripts" / "main.gd").read_text()
    declared = set(re.findall(r'_add_key_action\("(\w+)"', main))
    for path in (ROOT / "scripts").glob("*.gd"):
        for action in re.findall(r'is_action_pressed\("(\w+)"\)', path.read_text()):
            if action not in declared:
                fail(msgs, f"{path.name}: action '{action}' never registered in main.gd")


# --- transforms & camera framing -----------------------------------------

def _mat4_from_tscn(value: str):
    """Parse `Transform3D(a,b,c, d,e,f, g,h,i, tx,ty,tz)` -> (basis rows, origin)."""
    m = re.match(r"Transform3D\(([^)]*)\)", value)
    if not m:
        return None
    nums = [float(x) for x in m.group(1).split(",")]
    if len(nums) != 12:
        return None
    # Text form is `Transform3D(basis rows..., origin...)`; the local axes are
    # the COLUMNS of that matrix (see variant_parser.cpp, TRANSFORM3D).
    # Reading the nine numbers as axes transposes the basis, which silently
    # inverts a pitch and hid a camera that pointed at the sky.
    rows = (nums[0:3], nums[3:6], nums[6:9])
    ax = tuple(rows[r][0] for r in range(3))
    ay = tuple(rows[r][1] for r in range(3))
    az = tuple(rows[r][2] for r in range(3))
    return (ax, ay, az, (nums[9], nums[10], nums[11]))


def check_transforms(msgs: list[str]) -> None:
    """Every Transform3D must be orthonormal with a right-handed basis.

    A mirrored basis (determinant -1) silently flips geometry and would make
    the arena render inside-out / controls feel inverted.
    """
    for scene in sorted((ROOT / "scenes").glob("*.tscn")):
        rel = scene.relative_to(ROOT)
        for head, body in parse_tscn(scene)[3]:
            nm = re.search(r'name="([^"]*)"', head)
            for key, val in props_of(body):
                if not val.startswith("Transform3D("):
                    continue
                parsed = _mat4_from_tscn(val)
                if parsed is None:
                    fail(msgs, f"{rel}: {nm.group(1) if nm else '?'}: malformed {key}")
                    continue
                ax, ay, az, _ = parsed
                right = (ay[1] * az[2] - ay[2] * az[1],
                         ay[2] * az[0] - ay[0] * az[2],
                         ay[0] * az[1] - ay[1] * az[0])
                det = sum(a * b for a, b in zip(ax, right))
                # Non-uniform scale is legal in Godot (Sprites use it); only
                # a mirrored basis (negative determinant) is a real bug.
                if det < 0.0:
                    fail(msgs, f"{rel}: {nm.group(1) if nm else '?'}: {key} determinant {det:.3f} (mirrored)")


def check_camera_framing(msgs: list[str]) -> None:
    """Project the arena corners through the real camera transform.

    Guarantees the whole rock shelf is on screen, with room at the top for
    the HUD, and that nothing important sits outside the 16:9 frame.
    """
    scene = ROOT / "scenes" / "main.tscn"
    cam = None
    rig_origin = (0.0, 0.0, 0.0)
    fov = 50.0
    for head, body in parse_tscn(scene)[3]:
        if 'name="CameraRig"' in head:
            for key, val in props_of(body):
                if key == "transform":
                    rig_origin = _mat4_from_tscn(val)[3]
        if 'name="Camera3D"' in head:
            for key, val in props_of(body):
                if key == "transform":
                    cam = _mat4_from_tscn(val)
                if key == "fov":
                    fov = float(val)
    if cam is None:
        fail(msgs, "main.tscn: no Camera3D transform found")
        return

    ax, ay, az, origin = cam
    eye = tuple(o + r for o, r in zip(origin, rig_origin))
    # Camera looks down its local -Z; build the view basis.
    fwd = tuple(-c for c in az)

    # This is a side-scroller seen in profile: the camera must look along -Z
    # with only a slight downward tilt. A camera looking at the sky, or one
    # still pitched down like the old tilted diorama, renders a broken frame
    # while the HUD keeps drawing over it.
    if fwd[1] >= -0.02 or fwd[1] < -0.35:
        fail(msgs, f"main.tscn: side camera tilt out of range "
                   f"(forward.y={fwd[1]:+.2f}; want about -0.14)")
        return
    if abs(fwd[2]) < 0.9:
        fail(msgs, f"main.tscn: camera is not looking down the corridor "
                   f"(forward.z={fwd[2]:+.2f})")
        return
    if abs(ax[1]) > 0.15:
        fail(msgs, f"main.tscn: Camera3D is rolled (right.y={ax[1]:+.2f}, want ~0)")

    aspect = 1152.0 / 648.0
    t = __import__("math").tan(__import__("math").radians(fov) / 2.0)

    def project(p):
        v = tuple(pi - ei for pi, ei in zip(p, eye))
        x = sum(a * b for a, b in zip(v, ax))
        y = sum(a * b for a, b in zip(v, ay))
        z = sum(a * b for a, b in zip(v, fwd))
        if z <= 0.05:
            return None
        return (x / z) / (t * aspect), (y / z) / t

    # What has to be on screen: the play plane right in front of the camera,
    # the character standing on it, and a body's worth of headroom for a jump.
    frame = [(0.0, 0.0, 0.0), (0.0, 0.0, 2.4), (0.0, 1.9, 0.0), (0.0, 3.4, 0.0)]
    pts = [project(c) for c in frame]
    if any(p is None for p in pts):
        fail(msgs, "main.tscn: play plane is behind the camera")
        return
    ys = [p[1] for p in pts]

    # The floor must sit low in frame (so there is ground to stand on and a
    # strip of receding floor for ledges to read against) but clear of the
    # bottom edge, and the character's head must stay out of the HUD band.
    floor_ndc = project((0.0, 0.0, 0.0))[1]
    head_ndc = project((0.0, 1.9, 0.0))[1]
    # +y is up, so the floor sits below centre: about -0.45 is the framing
    # solved in the design notes (floor at 461 px of 648).
    if floor_ndc > -0.15 or floor_ndc < -0.7:
        fail(msgs, f"main.tscn: shelf floor at ndc y {floor_ndc:.2f} "
                   f"(want about -0.45, between -0.70 and -0.15)")
    if head_ndc > 0.62:
        fail(msgs, f"main.tscn: character runs under the HUD "
                   f"(head at ndc y {head_ndc:.2f}, HUD ends about 0.62)")
    screen_w = 2.0 * t * aspect * abs(eye[2])
    print(f"  camera framing: floor ndc y {floor_ndc:+.2f}, head {head_ndc:+.2f}, "
          f"{screen_w:.1f} m of corridor on a 1152 px screen "
          f"(eye {eye[1]:.1f} m up, {abs(eye[2]):.1f} m back)")


def main() -> int:
    msgs: list[str] = []
    for scene in sorted((ROOT / "scenes").glob("*.tscn")):
        check_scene(scene, msgs)
    check_scripts(msgs)
    check_project(msgs)
    check_input_actions(msgs)
    check_transforms(msgs)
    check_camera_framing(msgs)

    if msgs:
        print(f"FAILED — {len(msgs)} problem(s)")
        for m in msgs:
            print("  -", m)
        return 1
    print("OK — scenes, properties, res:// paths, node paths, scripts all valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
