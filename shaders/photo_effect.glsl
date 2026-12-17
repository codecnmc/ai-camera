#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 uSize;
uniform float uSmooth;
uniform float uBright;
uniform float uRosy;
uniform sampler2D uTexture;
#ifdef APPLY_LUT
uniform sampler2D uCube;
uniform float uAmount;
uniform float uEdge;
uniform float uTiles;
uniform vec3 uMin;
uniform vec3 uMax;
vec3 sliceColor(vec2 xy, float z) {
  vec2 tile = vec2(mod(z,uTiles),floor(z/uTiles));
  vec2 coord = (tile*uEdge + xy + vec2(.5))/(uEdge*uTiles);
  return texture(uCube,coord).rgb;
}
#endif
out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec4 original = texture(uTexture, uv);
  vec3 c = original.rgb;
  float cb = .5 - .168736*c.r - .331264*c.g + .5*c.b;
  float cr = .5 + .5*c.r - .418688*c.g - .081312*c.b;
  float mask = smoothstep(.28,.34,cb) * (1.-smoothstep(.49,.54,cb)) *
    smoothstep(.51,.55,cr) * (1.-smoothstep(.70,.76,cr)) * smoothstep(.06,.15,c.r);
  if (mask < .001) mask = 0.;
  if (uSmooth > 0. && mask > 0.) {
    vec3 sum = vec3(0.); float total = 0.; float contrast = 0.;
    vec2 radius = vec2(max(1., min(uSize.x,uSize.y)/600.)) / uSize;
    for (int y=-1; y<=1; y++) {
      for (int x=-1; x<=1; x++) {
        vec3 s = texture(uTexture, clamp(uv + vec2(float(x),float(y))*radius,vec2(0.),vec2(1.))).rgb;
        vec3 d = s-c;
        float distance2 = dot(d,d);
        contrast = max(contrast, distance2);
        float w = exp(-distance2*48.) * (x!=0 && y!=0 ? .65 : 1.);
        sum += s*w; total += w;
      }
    }
    c = mix(c,sum/total,uSmooth*mask*.85*(1.-smoothstep(.035,.16,contrast)));
  }
  c += (vec3(1.)-c)*uBright*mask*.24;
  c += vec3(.075,-.022,.012)*uRosy*mask;
  c = clamp(c,vec3(0.),vec3(1.));
#ifdef APPLY_LUT
  vec3 p = clamp((c-uMin)/(uMax-uMin),vec3(0.),vec3(1.))*(uEdge-1.);
  vec3 mapped = mix(sliceColor(p.xy,floor(p.z)),sliceColor(p.xy,ceil(p.z)),fract(p.z));
  c = mix(c,mapped,uAmount);
#endif
  fragColor = vec4(c,original.a);
}
