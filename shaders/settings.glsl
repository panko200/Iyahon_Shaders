// =====================================================
// AI OneShot Shader - 設定オプション一覧 (Oキーで変更可能)
// =====================================================

#define AO_QUALITY 2 // [0 1 2 3]
#define ENABLE_CONTACT_SHADOWS
#define SSGI_STRENGTH 2 // [0 1 2 3]
#define CAVE_DARKNESS 1 // [0 1 2]
#define VOLUMETRIC_FOG 2 // [0 1 2 3]
#define ENABLE_GODRAYS
#define ENABLE_VOXEL_LIGHT
#define VOXEL_LIGHT_RANGE 1 // [0 1 2 3]
//#define ENABLE_VOXEL_1X1
#define ENABLE_DYNAMIC_LIGHT
#define ENABLE_BLOOM

#define CLOUD_LAYERS 2 // [0 1 2]
#define GIANT_CLOUDS 1 // [0 1 2]
#define CLOUD_SHADOW_STRENGTH 2 // [0 1 2]
#define AURORA_MODE 1 // [0 1 2]
#define RAINBOW_MODE 1 // [0 1 2]
#define ENABLE_LENS_DROPS
#define ENABLE_GLASS_DROPS
#define ENABLE_PUDDLES

#define ENABLE_WATER_SSR
#define ENABLE_PROCEDURAL_LAVA
#define ENABLE_LAVA_HEAT_HAZE
#define DOF_STRENGTH 2 // [0 1 2 3]
#define EYE_ADAPTATION 2 // [0 1 2 3]
#define ENABLE_LENS_FLARE
#define CONTRAST_LEVEL 2 // [0 1 2 3]
#define VIBRANCE_LEVEL 1 // [0 1 2]

#define PBR_FORMAT 1 // [0 1 2]
#define NORMAL_STRENGTH 1 // [0 1 2]
#define ENABLE_POM
#define POM_DEPTH 1 // [0 1 2]
#define ENABLE_BLOCKLIGHT_PBR
#define CRYSTAL_SPARKLE 1 // [0 1 2]
#define ENABLE_GLOWING_SCULK
//#define ENABLE_GLOWING_ORES

bool getPlacedBlockLightColor(float id, out vec3 emitCol) {
    emitCol = vec3(0.0);
    if (abs(id - 10010.0) < 0.5) {
        emitCol = vec3(1.00, 0.54, 0.18);
        return true;
    } else if (abs(id - 10011.0) < 0.5 || abs(id - 10023.0) < 0.5) {
        emitCol = vec3(0.16, 0.88, 1.00);
        return true;
    } else if (abs(id - 10012.0) < 0.5) {
        emitCol = vec3(0.52, 0.94, 1.00);
        return true;
    } else if (abs(id - 10013.0) < 0.5 || abs(id - 10018.0) < 0.5 || abs(id - 10019.0) < 0.5) {
        emitCol = vec3(0.84, 0.32, 1.00);
        return true;
    } else if (abs(id - 10014.0) < 0.5 || abs(id - 10020.0) < 0.5) {
        emitCol = vec3(1.00, 0.24, 0.07);
        return true;
    } else if (abs(id - 10015.0) < 0.5) {
        emitCol = vec3(0.28, 1.00, 0.52);
        return true;
    } else if (abs(id - 10016.0) < 0.5) {
        emitCol = vec3(1.00, 0.98, 0.94);
        return true;
    }
    return false;
}

uint getPlacedBlockLightBit(float id) {
    if (abs(id - 10010.0) < 0.5) return 1u;
    if (abs(id - 10011.0) < 0.5 || abs(id - 10023.0) < 0.5) return 2u;
    if (abs(id - 10012.0) < 0.5) return 4u;
    if (abs(id - 10013.0) < 0.5 || abs(id - 10018.0) < 0.5 || abs(id - 10019.0) < 0.5) return 8u;
    if (abs(id - 10014.0) < 0.5 || abs(id - 10020.0) < 0.5) return 16u;
    if (abs(id - 10015.0) < 0.5) return 32u;
    if (abs(id - 10016.0) < 0.5) return 64u;
    return 0u;
}

vec3 decodePlacedLightMask(uint mask, out bool hasLight) {
    vec3 sum = vec3(0.0);
    float cnt = 0.0;
    if ((mask & 1u)  != 0u) { sum += vec3(1.00, 0.54, 0.18); cnt += 1.0; }
    if ((mask & 2u)  != 0u) { sum += vec3(0.16, 0.88, 1.00); cnt += 1.0; }
    if ((mask & 4u)  != 0u) { sum += vec3(0.52, 0.94, 1.00); cnt += 1.0; }
    if ((mask & 8u)  != 0u) { sum += vec3(0.84, 0.32, 1.00); cnt += 1.0; }
    if ((mask & 16u) != 0u) { sum += vec3(1.00, 0.24, 0.07); cnt += 1.0; }
    if ((mask & 32u) != 0u) { sum += vec3(0.28, 1.00, 0.52); cnt += 1.0; }
    if ((mask & 64u) != 0u) { sum += vec3(1.00, 0.98, 0.94); cnt += 1.0; }
    hasLight = (cnt > 0.5);
    if (!hasLight) return vec3(0.0);
    float peak = max(sum.r, max(sum.g, sum.b));
    return (peak > 0.001) ? (sum / peak) : vec3(0.0);
}

void evalSingleHandItem(int itemId, int blockLv, out vec3 lightCol, out float power) {
    power = float(blockLv) / 15.0;
    lightCol = vec3(1.0, 0.62, 0.26);

    if (itemId == 101) {
        lightCol = vec3(0.20, 0.88, 1.00);
        power = max(power, 0.82);
    } else if (itemId == 102) {
        lightCol = vec3(0.55, 0.94, 1.00);
        power = max(power, 0.85);
    } else if (itemId == 103) {
        lightCol = vec3(0.84, 0.34, 1.00);
        power = max(power, 0.68);
    } else if (itemId == 104) {
        lightCol = vec3(1.00, 0.24, 0.08);
        power = max(power, 0.80);
    } else if (itemId == 105) {
        lightCol = vec3(0.30, 1.00, 0.55);
        power = max(power, 0.72);
    } else if (itemId == 106) {
        lightCol = vec3(1.00, 0.98, 0.94);
        power = max(power, 0.88);
    }
}

vec3 computeDynamicHandLight(int id1, int lv1, int id2, int lv2, float dist, float facing) {
    #ifndef ENABLE_DYNAMIC_LIGHT
        return vec3(0.0);
    #else
        vec3 total = vec3(0.0);
        vec3 col1; float pow1;
        evalSingleHandItem(id1, lv1, col1, pow1);
        if (pow1 > 0.01) {
            float atten1 = pow(clamp(1.0 - dist / (11.5 * pow1 + 2.0), 0.0, 1.0), 2.05);
            total += col1 * atten1 * pow1;
        }

        vec3 col2; float pow2;
        evalSingleHandItem(id2, lv2, col2, pow2);
        if (pow2 > 0.01) {
            float atten2 = pow(clamp(1.0 - dist / (11.5 * pow2 + 2.0), 0.0, 1.0), 2.05);
            total += col2 * atten2 * pow2;
        }
        return total * facing * 2.25;
    #endif
}

float getNormalMapScale() {
    #if NORMAL_STRENGTH == 0
        return 0.60;
    #elif NORMAL_STRENGTH == 2
        return 1.55;
    #else
        return 1.05;
    #endif
}

float getPomDepth() {
    #if POM_DEPTH == 0
        return 0.085;
    #elif POM_DEPTH == 2
        return 0.215;
    #else
        return 0.145;
    #endif
}

#ifdef ENABLE_VOXEL_1X1
    #if VOXEL_LIGHT_RANGE == 0
        #define VOXEL_SIZE 64
        #define VOXEL_WG 16
    #elif VOXEL_LIGHT_RANGE == 2
        #define VOXEL_SIZE 192
        #define VOXEL_WG 48
    #elif VOXEL_LIGHT_RANGE == 3
        #define VOXEL_SIZE 256
        #define VOXEL_WG 64
    #else
        #define VOXEL_SIZE 128
        #define VOXEL_WG 32
    #endif
#else
    #define VOXEL_SIZE 64
    #define VOXEL_WG 16
#endif

const float VOXEL_SIZE_F = float(VOXEL_SIZE);
const float VOXEL_HALF_F = VOXEL_SIZE_F * 0.5;
const int   VOXEL_HALF_I = VOXEL_SIZE / 2;

float getVoxelScale() {
    #ifdef ENABLE_VOXEL_1X1
        return 1.0;
    #elif VOXEL_LIGHT_RANGE == 0
        return 1.0;
    #elif VOXEL_LIGHT_RANGE == 2
        return 3.0;
    #elif VOXEL_LIGHT_RANGE == 3
        return 4.0;
    #else
        return 2.0;
    #endif
}

float getVoxelDecay() {
    #ifdef ENABLE_VOXEL_1X1
        return 0.895;
    #elif VOXEL_LIGHT_RANGE == 0
        return 0.895;
    #elif VOXEL_LIGHT_RANGE == 2
        return 0.725;
    #elif VOXEL_LIGHT_RANGE == 3
        return 0.650;
    #else
        return 0.805;
    #endif
}

float getVoxelWallPass() {
    #ifdef ENABLE_VOXEL_1X1
        return 0.06;
    #elif VOXEL_LIGHT_RANGE == 0
        return 0.06;
    #elif VOXEL_LIGHT_RANGE == 2
        return 0.52;
    #elif VOXEL_LIGHT_RANGE == 3
        return 0.68;
    #else
        return 0.48;
    #endif
}

float getVoxelMaxRangeBlocks() {
    return (VOXEL_HALF_F - 1.0) * getVoxelScale();
}

ivec3 worldToVoxelCell(vec3 wPos, vec3 camPos) {
    float s = getVoxelScale();
    return ivec3(floor(wPos / s)) - ivec3(floor(camPos / s)) + ivec3(VOXEL_HALF_I);
}

vec3 worldToVoxelPosF(vec3 wPos, vec3 camPos) {
    float s = getVoxelScale();
    return (wPos / s) - floor(camPos / s) + vec3(VOXEL_HALF_F);
}