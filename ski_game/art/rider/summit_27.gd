extends RefCounted
## Original, font-independent race bib. Keep the vector art with the project:
## all rider graphics can be constructed without an editor texture import.

const ART := """<svg xmlns="http://www.w3.org/2000/svg" width="256" height="384" viewBox="0 0 256 384">
  <!-- Original Summit Line race shell. Large fields survive the chase camera;
       the two equal edge colours meet around the flanks. No font dependency. -->
  <path fill="#d94a29" d="M0 0h256v384H0z"/>
  <path fill="#252e3d" d="M0 0h256v31l-83 8h-90L0 31z"/>
  <path fill="#f06a38" d="M0 36l78 8 50 23 50-23 78-8v35l-72 7-56 20-56-20L0 71z"/>
  <path fill="#253f4d" d="M0 70l65 12 63 23 63-23 65-12v200l-58 8-70 33-70-33L0 270z"/>
  <path fill="#15878d" d="M0 78l61 13 67 23 67-23 61-13v23l-54 10-74 25-74-25L0 101z"/>
  <path fill="#d5e5df" d="M0 125l35-17 39-8 54 18 54-18 39 8 35 17v107l-39 5-15 24-74 37-74-37-15-24-39-5z"/>
  <path fill="#f6f1da" d="M39 112l35-12 54 18 54-18 35 12-9 77-13 56-67 32-67-32-13-56z"/>
  <!-- A cut-stencil 27: hand-drawn, open counters, readable from the chase. -->
  <path fill="#173748" d="M63 137l10-8h46l10 12-5 28-34 28h30l-4 20H54l4-23 43-36 2-9H82l-2 10H59zM137 129h60l-3 19-39 69h-25l42-68h-39z"/>
  <path fill="#16878b" d="M84 229h85l-9 7H95z"/>
  <path fill="#ffba51" d="M128 244l10-8h15l-25 20-25-20h15z"/>
  <path fill="#ad3527" d="M0 282l63 8 65 31 65-31 63-8v15l-60 6-68 32-68-32-60-6z"/>
  <path fill="#f07539" d="M0 302l49 8-19 33-30 5zM256 302l-49 8 19 33 30 5z"/>
  <path fill="#243848" d="M0 355l62-7 66 8 66-8 62 7v29H0z"/>
  <path fill="#14858a" d="M0 359l62-7 66 8 66-8 62 7v5l-62-6-66 8-66-8-62 6z"/>
</svg>
"""
static var _material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material != null:
		return _material
	var print := Image.new()
	var loaded := print.load_svg_from_string(ART)
	assert(loaded == OK, "Could not rasterize the Summit Line race shell")
	print.generate_mipmaps()
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/rider_shell.gdshader")
	_material.set_shader_parameter("shell_print", ImageTexture.create_from_image(print))
	return _material
