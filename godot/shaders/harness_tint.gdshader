shader_type canvas_item;
// HarnessRig Stage 1 — 하네스 등급 팔레트 틴팅 셰이더 (Godot 4.3, canvas_item)
//
// 입력: godot/assets/harness/common/{head,body,gloves,legs}.png (또는 Stage 2
//       오버라이드 {species_id}/{slot}.png) — 무채색 4계조 그레이스케일 96×96 RGBA.
// 출력: 밝기 밴드를 등급 팔레트(harness.json → gradePalette) 4색으로 치환, 알파는 원본 유지.
//
// 밴드(그레이스케일 값, build_harness_layers.py와 1:1):
//   lum <= 0.34  → dark_color   (D=56,  어두운 외곽/그림자)
//   lum <= 0.66  → main_color   (M=130, 본체)
//   lum <= 0.94  → light_color  (L=212, 하이라이트)
//   lum >  0.94  → gem_color    (G=255, 젬 마커)
//
// Godot 4 canvas_item에서 vertex()의 COLOR는 "버텍스 색 × CanvasItem.modulate × self_modulate"
// (텍스처가 곱해지기 전 값)이고, fragment()의 COLOR 입력은 거기에 texture(TEXTURE, UV)가
// 한 번 더 곱해진 값이다. 따라서 fragment()의 COLOR.rgb를 tint에 곱하면 텍스처 루미넌스가
// 이중 곱셈되고 알파도 제곱되므로, 모듈레이션은 vertex()에서 varying으로 따로 넘기고
// 밴드 판정은 texture(TEXTURE, UV) 원본으로 수행한다. 노드 modulate·페이드와 호환된다.
//
// 셰이더를 끈 경우의 폴백(HarnessRig.use_tint_shader = false 또는 셰이더 파일 부재):
//   material = null, sprite.modulate = 등급 팔레트의 main_color.
//   그레이스케일 텍스처에 대표색이 곱해져 단색 실루엣 틴트로 동작한다(젬/하이라이트
//   구분은 사라지지만 가시성·정렬·등급색은 그대로 유지).

uniform vec4 main_color : source_color = vec4(0.611765, 0.639216, 0.686275, 1.0);
uniform vec4 dark_color : source_color = vec4(0.294118, 0.333333, 0.388235, 1.0);
uniform vec4 light_color : source_color = vec4(0.898039, 0.905882, 0.921569, 1.0);
uniform vec4 gem_color : source_color = vec4(0.819608, 0.835294, 0.858824, 1.0);
uniform bool tint_enabled = true;

const float BAND_DARK_MAX = 0.34;
const float BAND_MAIN_MAX = 0.66;
const float BAND_LIGHT_MAX = 0.94;

// vertex()의 COLOR(= 버텍스 색 × modulate × self_modulate, 텍스처 곱 이전)를 fragment로 전달.
varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	// 밴드 판정용 원본 그레이스케일 텍스처. fragment()의 COLOR 입력은 여기에
	// v_modulate와 텍스처가 이미 곱해진 값이므로 그대로 tint에 곱하면 안 된다.
	vec4 src = texture(TEXTURE, UV);
	vec3 tint = src.rgb;
	if (tint_enabled) {
		float lum = src.r; // 그레이스케일(R==G==B) 입력 전제
		if (lum > BAND_LIGHT_MAX) {
			tint = gem_color.rgb;
		} else if (lum > BAND_MAIN_MAX) {
			tint = light_color.rgb;
		} else if (lum > BAND_DARK_MAX) {
			tint = main_color.rgb;
		} else {
			tint = dark_color.rgb;
		}
	}
	// COLOR는 fragment()의 최종 출력값이다(엔진이 다시 텍스처를 곱하지 않는다).
	// RGB는 등급 팔레트 색 × 모듈레이션, 알파는 텍스처 알파 × 모듈레이션 알파.
	COLOR = vec4(tint * v_modulate.rgb, src.a * v_modulate.a);
}
