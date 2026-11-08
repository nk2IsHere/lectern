// The frame's constant buffers. The slicer swaps a translated shader's raw
// block for its block here, by name; the renderer fills them by member name.
// A matrix's [i] is its i-th stored row of four floats.

uniform BufferCamera {
  mat4 sViewProjectionMatrix;
  vec4 sTransposeViewZ;
  float sTanCameraHFOV;
  float sTanCameraVFOV;
  float sCameraNear;
  float sCameraFar;
  float sExposure;
  float sExposedColorToBuffer;
  float sBufferToExposedColor;
  float sCameraAspectRatio;
  vec2 sUnprojectDepthParam;
  vec2 sInvGameSize;
  vec3 sCameraPosition;
  float sSharpDetailFilter;
  vec4 sViewport;
  vec4 sBackbufferParams;
  vec4 sHBAOBufferParams;
  mat4 sProjectionMatrix;
  mat4 sViewMatrix;
  mat4 sInvViewMatrix;
  mat4 sInvViewProjectionMatrix;
  mat4 sPrevViewProjectionMatrix;
  mat4 sViewToPrevViewMatrix;
  vec2 sCameraFilterSize;
  vec2 sRelativePresentationScale;
  vec4 sCameraClipPlanes[4];
  ivec4 sViewportInt;
} Camera;

uniform BufferScene {
  vec4 sColorPlaneColor;
  vec4 sFogColor;
  vec3 sShadowColor;
  float sBrushMipBias;
  vec2 sFogParams;
  float sShadowLightBleedReduction;
  float sShadowCinLightBleedReduction;
  vec2 sShadowMomentDepthBias;
  vec2 sShadowCinMomentDepthBias;
  vec4 sTetrahedralMatrices[12];
  float sShadowAtlasResolution;
  float sShadowAtlasInvResolution;
  float pad0;
  float pad1;
  float sHDRRange;
  float sGlobalLevelScalar;
  float sGlobalLevelAdder;
  float sGlobalLevelIntensity;
  mat4 sLineSamplingOffsets;
  float sNPRLineAlphaFalloff;
  float sNPRLineAlphaBias;
  float sNPRLineFalloff;
  float sNPRLineBias;
  float sMaterialSceneTime;
} Scene;

uniform BufferScene_Tool {
  vec4 sDebugDiffuseMaterialOverride;
  vec4 sDebugSpecularMaterialOverride;
  vec4 sDebugAlphaOverride;
  float sDebugEnable;
  float sDebugStaticLightScale;
  float sDebugDynamicLightScale;
  float sDebugDiffuseLightOverride;
  uint sDebugRenderMode;
} SceneTool;

uniform BufferObject {
  vec4 sWorldMatrix[3];
  vec4 sPrevWorldMatrix[3];
  float sObjectAlpha;
  float sObjectMaterialTime;
  float sRecieveShadowsIntensity;
  float sRecieveShadowsDoublesided;
  float sObjectBrushNearDetailBias;
  float sObjectBrushFarDetailBias;
  float sObjectBrushScale;
  float sObjectBrushScaleByVertex;
  vec3 sObjectDiffuseColor;
  float sObjectRimBumpDepth;
  vec3 sObjectReflectionColor;
  float sObjectReflectionMipCount;
  vec4 sEnlightenUVTransform;
  vec3 sReflectionMatrix0;
  float sReflectionIntensityShadow;
  vec3 sReflectionMatrix1;
  vec3 sReflectionMatrix2;
  float pad0;
  int sStencilRef;
  int sStencilMask;
} Object;

uniform BufferInstance {
  vec4 sLightmapTransform;
  vec4 sTexCoordTransform0;
  vec4 sTexCoordTransform1;
  vec4 sTexCoordTransform2;
  vec4 sTexCoordTransform3;
  vec3 sMeshPositionScale;
  float sBatchLightmapIntensity;
  vec3 sMeshPositionOffset;
  float sAlphaRef;
  vec3 sMeshPositionWScale;
  float sLightmapPageIndex;
} Instance;

uniform BufferLights {
  vec4 sLightMinDistance;
  vec4 sLightInvDeltaDistance;
  vec4 sLightPositionX;
  vec4 sLightPositionY;
  vec4 sLightPositionZ;
  vec4 sSHParam0;
  vec4 sSHParam123[3];
  vec4 sSHParam45678[5];
  vec4 sSHMin;
  vec3 sLightPrimaryShadowDirection;
  vec4 sLightWrapAroundA;
  vec4 sLightWrapAroundB;
  vec4 sLightToonOpacity;
  vec4 sLightAmbientOcclusion;
  vec4 sLightColorCorrection;
  vec4 sLight0Color;
  vec4 sLight0SpecularColor;
  vec3 sLightPrimaryRimDirection;
  float sLightPrimaryRimWrapAround;
  vec3 sLightPrimaryRimColor;
  float sLightPrimaryRimOcclusion;
  vec4 sLightColorR;
  vec4 sLightColorG;
  vec4 sLightColorB;
  vec4 sLightSpecularColorR;
  vec4 sLightSpecularColorG;
  vec4 sLightSpecularColorB;
  vec4 sLightRimColorR;
  vec4 sLightRimColorG;
  vec4 sLightRimColorB;
  vec4 sLightRimWrapAround;
  vec4 sLightRimOcclusion;
  vec4 sLightReflectionSHParams;
  vec3 sLightmapSpecularPosition;
  float sLightmapSpecularIntensity;
  vec4 sCellColors0[4];
  vec4 sCellColors1[4];
  vec4 sCellColors2[4];
  vec4 sCellColors3[4];
  vec4 sCellBlendMode;
  vec4 sCellLayerWeight;
  vec4 sLightEnabled;
  vec4 sLightIntensity;
  vec4 sLightBlendMask;
  vec4 sNPRSpecularIntensity;
} Lights;

uniform BufferLightEnv {
  vec3 sLightEnvKeyColor;
  float sLightEnvKeyDiffuseIntensity;
  vec2 sLightEnvKeyWrap;
  float sLightEnvKeySpecularIntensity;
  float sLightEnvKeyOpacity;
  vec3 sLightEnvKeyDirection;
  float sLightEnvKeyShadowModulatedIntensity;
  vec3 sLightEnvKeyNPRBandThresholds;
  float sLightEnvKeyNPRBanding;
  float sLightEnvKeyShadowFadeScale;
  float sLightEnvKeyShadowFadeBias;
  float sLightEnvKeyShadowMaxDistance;
  float sKeyLightHBAOParam;
  vec3 sLightEnvFogColor;
  float sLightEnvFogStartDistance;
  float sLightEnvFogMinOpacity;
  float sLightEnvFogHeightFalloff;
  float sLightEnvFogDensity;
  float sLightEnvEnlightenIntensity;
  vec4 sLightGroupTileIndices;
  vec4 sLightEnvKeyShadowMatrices[12];
  vec4 sLightEnvKeyShadowViewports[4];
  uvec4 sLightEnvValidLightMask;
  uint sLightEnvCount;
  uint sLightEnvKeyShadowArrayIndices;
  uint sLightEnvGridDepthSliceCount;
  uint sLightEnvGridLog2TileSize;
} LightEnv;

uniform BufferLightCin {
  vec3 sLightCinColor0;
  float sLightCinDiffuseIntensity0;
  vec2 sLightCinWrap0;
  float sLightCinSpecularIntensity0;
  float sLightCinShadowIntensity0;
  vec3 sLightCinDirection0;
  float sLightCinAmbientOcclusion0;
  vec3 sLightCinColor1;
  float sLightCinDiffuseIntensity1;
  vec2 sLightCinWrap1;
  float sLightCinSpecularIntensity1;
  float sLightCinShadowIntensity1;
  vec3 sLightCinDirection1;
  float sLightCinAmbientOcclusion1;
  vec3 sLightCinColor2;
  float sLightCinDiffuseIntensity2;
  vec2 sLightCinWrap2;
  float sLightCinSpecularIntensity2;
  float sLightCinShadowIntensity2;
  vec3 sLightCinDirection2;
  float sLightCinAmbientOcclusion2;
  vec4 sLightCinWorldToShadow[3];
  float sLightCinShadowMinDistance;
  float sLightCinShadowInvDeltaDistance;
  float sLightCinLightEnvIntensity;
  float pad0;
  float sLightCinEnlightenIntensity;
  float sLightCinEnlightenSaturation;
} LightCin;

uniform BufferSkinning {
  uvec4 sBoneMatrixLocation;
  vec4 sBoneMatrixLocationf;
} Skinning;

uniform BufferShadow {
  vec3 sShadowDirection;
  float sShadowLightIntensity;
  vec3 sShadowPosition;
  float sShadowFilterRadius;
  vec4 sShadowLightColor;
  vec4 sShadowGutterColor;
  vec4 sShadowMatrix0[4];
  vec4 sShadowMatrix1[4];
  vec4 sShadowMatrix2[4];
  vec4 sShadowMatrix3[4];
  mat4 sShadowViewMatrix;
  vec4 sShadowViewport;
  vec4 sShadowPCFKernel[4];
  vec4 sShadowTextureMatrix0;
  vec2 sShadowTextureMatrix1;
  float sShadowDistanceScale;
  float sShadowDistanceBias;
  vec3 sShadowSceneMin;
  float sShadowCascadeSplitLambda;
  vec3 sShadowSceneMax;
  float sShadowCascadeCount;
  float sShadowMinDepth;
  float sShadowMaxDepth;
  float sShadowSoftness;
  float sShadowInvRadius;
  float sShadowDistanceFalloff;
  float sShadowInvDeltaCosConeAngle;
  float pad0;
  float pad1;
  float sShadowLightGroupMask;
  float sShadowLightTileIndex;
  vec3 sShadowGridCellSize;
  float sShadowCosOuterAngle;
  uint sShadowArrayIndex;
  uint sShadowMapResolution;
} Shadow;

uniform BufferParticle {
  vec2 sTextureSheetParams;
  vec2 sParticlePivotParams;
  vec2 sParticleLinearDepthAlphaScaleBias;
} Particle;

uniform BufferSimple {
  vec4 sSimpleColor;
  vec4 sClipPlane;
  vec4 sTextureMatrix0;
  vec2 sTextureMatrix1;
  float sTextSmoothness;
  vec4 sPrimitiveParams;
  uvec2 sCopyOffset;
  uvec2 sCopySize;
  uint sIndex;
} Simple;

uniform BufferGaussian {
  vec4 sGaussianRow0;
  vec4 sGaussianRow1;
  vec4 sGaussianRow2;
  vec4 sGaussianRow3;
  vec4 sGaussianRow4;
} Gaussian;

uniform BufferPost {
  vec4 sFxaaConsoleRcpFrameOpt;
  vec4 sFxaaConsoleRcpFrameOpt2;
  vec4 sFxaaConsole360RcpFrameOpt2;
  vec4 sFxaaConsole360ConstDir;
  vec4 sTonemapParams;
  vec4 sTonemapToeCoeff;
  vec4 sTonemapShoulderCoeff;
  vec4 sTonemapFarToeCoeff;
  vec4 sTonemapFarShoulderCoeff;
  float sTonemapCutoff;
  float sTonemapFarCutoff;
  float sBloomThreshold;
  float sBloomIntensity;
  float sLevelScalar;
  float sLevelAdder;
  float sLevelIntensity;
  float sScreenSpaceDepthOffset;
  float sDepthOfFieldNear;
  float sDepthOfFieldFar;
  float sDepthOfFieldNearRamp;
  float sDepthOfFieldFarRamp;
  float sDepthOfFieldNearMax;
  float sDepthOfFieldFarMax;
  float sDepthOfFieldVignetteMax;
  float sDofResolutionFraction;
  float sDofNearBlurRadiusPixels;
  float sDofInvNearBlurRadiusPixels;
  float sZRange;
  float sDofMaxCocRadiusPixels;
  float sDofFarRadiusRescale;
  float sDofDebug;
  float sDofNearBlurryPlaneZ;
  float sDofNearSharpPlaneZ;
  float sDofFarSharpPlaneZ;
  float sDofFarBlurryPlaneZ;
  float sDofNearScale;
  float sDofFarScale;
  vec4 sVignetteTint;
  vec4 sRadialBlurTint;
  float sRadialBlurInRadius;
  float sRadialBlurInvDeltaRadius;
  float sRadialBlurIntensity;
  float sRadialBlurScale;
  vec4 sTonemapRGBToeCoeffs[4];
  vec4 sTonemapRGBShoulderCoeffs[4];
  vec4 sTonemapRGBCutoffs;
  vec4 sTonemapRGBFarCutoffs;
  vec4 sTonemapRGBFarToeCoeffs[4];
  vec4 sTonemapRGBFarShoulderCoeffs[4];
  vec3 sTonemapRGBWhitePoint;
  float sTonemapWhitePoint;
  vec3 sTonemapRGBFarWhitePoint;
  float sTonemapFarWhitePoint;
  float sVignetteStart;
  float sVignetteRange;
  float sVignetteFalloff;
  float pad0;
  float sMotionBlurIntensity;
  float sScreenSpaceDepthScale;
  float sDofFarResolutionFraction;
  float sDofCoverageBoost;
  float sDofFarBlurRadius;
  float sZNearClip;
  float sDofStrength;
  float sBokehBrightnessDeltaThreshold;
  float sBokehBrightnessThreshold;
  float sBokehBlurThreshold;
  float sBokehMinSize;
  float sBokehMaxSize;
  float sBokehFalloff;
  float sBokehDomainSizeX;
  float sBokehDomainSizeY;
  int sMaxBokehVertices;
  vec3 sBokehAberrationOffsetsX;
  float sForceLinearDepthOffset;
  vec3 sBokehAberrationOffsetsY;
} Post;

uniform BufferBrush {
  float sBrushNearDetail;
  float sBrushFarDetail;
  float sBrushFar;
  float sBrushInvFar;
  float sBrushOutlineThreshold;
  float sBrushOutlineColorThreshold;
  float sBrushOutlineFalloff;
  float sBrushOutlineScale;
  float sBrushNearScale;
  float sBrushFarScale;
  float sBrushFarRamp;
  float sBrushFarMaxScale;
  vec2 sBrushFilterSize;
  vec2 sBrushFilterMax;
  float sBrushOutlineSize;
  float sBrushFarScaleBoost;
} Brush;

uniform BufferLightEnvData_High {
  uvec4 sLightEnvPositionData[128];
  uvec4 sLightEnvDirectionData[128];
  uvec4 sLightEnvColorData[128];
  uvec4 sLightEnvShadowViewportData[128];
  uvec4 sLightEnvShadowMatrixData[256];
} LightEnvDataHigh;

uniform BufferLightEnvData_Medium {
  uvec4 sLightEnvPositionData[64];
  uvec4 sLightEnvDirectionData[32];
  uvec4 sLightEnvColorData[64];
  uvec4 sLightEnvShadowViewportData[64];
  uvec4 sLightEnvShadowMatrixData[128];
} LightEnvDataMedium;

uniform BufferLightEnvData_Medium2 {
  vec4 sLightEnvPositionData[4];
  vec4 sLightEnvDirectionData[4];
  vec4 sLightEnvAttenuationData[4];
  vec4 sLightEnvShadowLayerData[4];
  vec4 sLightEnvColorData[8];
} LightEnvDataMedium2;

uniform BufferLightEnvView {
  float sLightGridZScale;
  float sLightGridZBias;
} LightEnvView;

uniform BufferLightAmbient {
  vec4 sLightAmbientSHR;
  vec4 sLightAmbientSHG;
  vec4 sLightAmbientSHB;
} LightAmbient;

uniform BufferShadowVolume {
  vec4 sShadowVolumeTextureScale[4];
  vec4 sShadowVolumeTextureBias[4];
  vec4 sShadowVolumeMatrixData[12];
} ShadowVolume;

uniform BufferMesh {
  uint sMeshVertexCount;
  uint sMeshDstVertexCapacity;
  uint sMeshNormalCount;
  uint sMeshSrcVertexStride;
  uint sMeshDstVertexStride;
  uint sMeshSrcVertexUVStride;
  int sMeshNormal0SrcOffset;
  int sMeshNormal1SrcOffset;
  int sMeshNormal2SrcOffset;
  int sMeshTexCoord0SrcOffset;
  int sMeshTexCoord1SrcOffset;
  int sMeshColor0SrcOffset;
  int sMeshColor1SrcOffset;
  int sMeshNormal0DstOffset;
  int sMeshNormal1DstOffset;
  int sMeshNormal2DstOffset;
  int sMeshTexCoord0DstOffset;
  int sMeshTexCoord1DstOffset;
  int sMeshColor0DstOffset;
  int sMeshColor1DstOffset;
} Mesh;

uniform BufferMeshBatch {
  uint sMeshBatchIndex;
  uint sMeshBatchStartIndex;
  uint sMeshBatchNumPrimitives;
  uint sMeshBatchAdjacencyStartIndex;
} MeshBatch;

uniform BufferMeshDynamicBatch {
  uint sMeshLineGenerationBatchIndex;
  uint sMeshBatchVertexOffset;
  uint sMeshBatchVertexCapacity;
} MeshDynamicBatch;

uniform BufferMeshDebugBatch {
  vec4 sMeshBatchDebug;
} MeshDebugBatch;

uniform BufferHBAO {
  vec4 sUVToView;
  vec4 sBaseColor;
  vec4 sTargetScale;
  vec4 sFullRes_TexelSize;
  vec4 sLayerRes_TexelSize;
  vec4 sJitter;
  vec4 sHBAOScreenParams;
  vec4 sBlurScreenParams;
  vec4 sProjectionParams;
  vec2 sDeinterleaving_Offset00;
  vec2 sDeinterleaving_Offset10;
  vec2 sDeinterleaving_Offset01;
  vec2 sDeinterleaving_Offset11;
  vec2 sLayerOffset;
  float sDistanceFalloff;
  float sHBAODepthRange;
  float sRadius;
  float sMaxRadiusPixels;
  float sNegInvRadius2;
  float sAngleBias;
  float sAOmultiplier;
  float sIntensity;
  float sNoiseTexSize;
  float sBlurSharpness;
  float sColorBleedSaturation;
  float sAlbedoMultiplier;
  float sLuminanceInfluence;
  float sMaxDistance;
} HBAO;

uniform BufferMaterial_Tool {
  vec4 sMaterialSelectedColor_Tool;
} MaterialTool;
