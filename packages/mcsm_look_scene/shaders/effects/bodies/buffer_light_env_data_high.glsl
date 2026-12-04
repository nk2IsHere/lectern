// Minecraft2.exe's BufferLightEnvData_High, as the slice's buffers.glsl lays it out.
uniform BufferLightEnvData_High {
  uvec4 sLightEnvPositionData[128];
  uvec4 sLightEnvDirectionData[128];
  uvec4 sLightEnvColorData[128];
  uvec4 sLightEnvShadowViewportData[128];
  uvec4 sLightEnvShadowMatrixData[256];
} LightEnvDataHigh;
