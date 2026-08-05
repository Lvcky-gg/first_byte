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
@(private)
SKIN_FS :: `#version 330

in vec2 fragTexCoord;
in vec4 fragColor;
in vec3 fragNormal;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

out vec4 finalColor;

void main()
{
    vec4 base = texture(texture0, fragTexCoord)*colDiffuse*fragColor;

    vec3 key = normalize(vec3(-0.45, 0.82, 0.35));
    float lambert = max(dot(normalize(fragNormal), key), 0.0);
    float fill = 0.34 + 0.16*fragNormal.y;   // sky above, ground below
    float shade = clamp(fill + 0.72*lambert, 0.0, 1.35);

    finalColor = vec4(base.rgb*shade, base.a);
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
