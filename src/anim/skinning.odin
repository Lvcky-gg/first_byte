package anim

import rl "vendor:raylib"

// The GPU skinning shader, inline rather than in assets/.
//
// It is code, not art: it has no authoring source, it never gets iterated on by
// an artist, and shipping it as a file would mean teaching the asset pipeline a
// new kind purely to carry two strings. If a real shader library appears later
// (the F1 lighting pass will want one) that is the point to reconsider.
//
// The attribute and uniform names are fixed by raylib -- it binds vertexBoneIds
// and vertexBoneWeights by name and uploads mesh.boneMatrices into boneMatrices
// only when the shader declares them.

@(private)
SKIN_VS :: `#version 330

in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexNormal;
in vec4 vertexColor;
in vec4 vertexBoneIds;
in vec4 vertexBoneWeights;

#define MAX_BONE_NUM 128
uniform mat4 boneMatrices[MAX_BONE_NUM];

uniform mat4 mvp;
uniform mat4 matModel;
uniform mat4 matNormal;

out vec2 fragTexCoord;
out vec4 fragColor;
out vec3 fragNormal;

void main()
{
    int b0 = int(vertexBoneIds.x);
    int b1 = int(vertexBoneIds.y);
    int b2 = int(vertexBoneIds.z);
    int b3 = int(vertexBoneIds.w);

    vec4 p = vec4(vertexPosition, 1.0);
    vec4 skinned =
        vertexBoneWeights.x * (boneMatrices[b0] * p) +
        vertexBoneWeights.y * (boneMatrices[b1] * p) +
        vertexBoneWeights.z * (boneMatrices[b2] * p) +
        vertexBoneWeights.w * (boneMatrices[b3] * p);

    vec4 n = vec4(vertexNormal, 0.0);
    vec4 sn =
        vertexBoneWeights.x * (boneMatrices[b0] * n) +
        vertexBoneWeights.y * (boneMatrices[b1] * n) +
        vertexBoneWeights.z * (boneMatrices[b2] * n) +
        vertexBoneWeights.w * (boneMatrices[b3] * n);

    fragTexCoord = vertexTexCoord;
    fragColor = vertexColor;
    fragNormal = normalize(vec3(matNormal*vec4(sn.xyz, 0.0)));

    gl_Position = mvp*vec4(skinned.xyz, 1.0);
}
`

// There is no lighting pass yet (that is F1), and a flat-shaded character makes
// animation almost impossible to read -- a limb swinging through a uniformly
// coloured silhouette barely changes the image. One hardcoded key direction
// plus fill is enough to see the motion. It comes out when real lighting lands.
//
// It also carries a small emissive term, keyed off how blue a texel is rather
// than off an emission mask. The Runereader's head is a lit slab of glyphs and
// it should not go dark when the character does. Measured on the base colour
// map: only 0.28% of texels are markedly blue (mean rgb 72,100,127) and
// everything else is warm rag and iron, so blueness isolates the glyphs on its
// own. A real emission map is the right answer once any character needs one --
// this costs no asset and no budget.
@(private)
SKIN_FS :: `#version 330

in vec2 fragTexCoord;
in vec4 fragColor;
in vec3 fragNormal;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

out vec4 finalColor;

// How blue a texel must be before it counts as glyph rather than cloth. The
// band sits above the material's own faint blue-grey and below the brightest
// glyph, which measured 56/255 of blue excess.
const float GLOW_LO = 0.055;
const float GLOW_HI = 0.150;
const vec3  GLOW_COL = vec3(0.42, 0.72, 1.0);
const float GLOW_STRENGTH = 0.55;   // faint: it reads in gloom, not in daylight

void main()
{
    vec4 base = texture(texture0, fragTexCoord)*colDiffuse*fragColor;

    vec3 key = normalize(vec3(-0.45, 0.82, 0.35));
    float lambert = max(dot(normalize(fragNormal), key), 0.0);
    float fill = 0.34 + 0.16*fragNormal.y;   // sky above, ground below
    float shade = clamp(fill + 0.72*lambert, 0.0, 1.35);

    // Added after shading, not before: emission is light the surface makes, so
    // it must not be dimmed by the light falling on it.
    float blueness = base.b - max(base.r, base.g);
    float emissive = smoothstep(GLOW_LO, GLOW_HI, blueness);

    vec3 lit = base.rgb*shade + GLOW_COL*emissive*GLOW_STRENGTH;
    finalColor = vec4(lit, base.a);
}
`

// Returns a zeroed Shader if compilation fails; callers fall back to raylib's
// default material, which draws the mesh in bind pose rather than not at all.
load_skinning_shader :: proc() -> rl.Shader {
	s := rl.LoadShaderFromMemory(SKIN_VS, SKIN_FS)
	if !rl.IsShaderValid(s) do return {}
	// raylib only uploads mesh.boneMatrices when this location resolved
	s.locs[rl.ShaderLocationIndex.BONE_MATRICES] = rl.GetShaderLocation(s, "boneMatrices")
	return s
}

// Points every material of `model` at `shader`, so DrawModel skins it.
use_skinning :: proc(model: rl.Model, shader: rl.Shader) {
	if !rl.IsShaderValid(shader) do return
	for i in 0 ..< int(model.materialCount) {
		model.materials[i].shader = shader
	}
}
