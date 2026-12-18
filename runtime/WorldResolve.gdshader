shader_type canvas_item;
render_mode unshaded;
uniform bool behind_walls = false;
void fragment() {
 if (behind_walls) {
  // Don't composite translucent contact shadows over the visible player twice.
  if (COLOR.a < 0.65) discard;
  vec2 stride = max(vec2(1.0), round(1.0 / (vec2(940.0,560.0) * SCREEN_PIXEL_SIZE)));
  vec2 phase = mod(FRAGCOORD.xy, 2.0 * stride);
  if ((phase.x <= stride.x) == (phase.y <= stride.y)) discard;
 }
 vec3 scene=max(COLOR.rgb,vec3(0.0))*1.12;
 // Preserve midtones. Shoulder rolls over highlights while retaining source hue.
 float peak=max(scene.r,max(scene.g,scene.b));
 scene*=1.+.18*(1.-smoothstep(.012,.15,peak));
 peak=max(scene.r,max(scene.g,scene.b));
 float excess=max(peak-.54,0.);
 float mapped=min(peak,.54)+excess/(1.+excess/.46);
 vec3 compressed=scene*(mapped/max(peak,.000001));
 compressed=mix(compressed,vec3(mapped),.24*smoothstep(1.4,6.,peak));
 COLOR.rgb=mix(12.92*compressed,1.055*pow(compressed,vec3(1./2.4))-.055,step(vec3(.0031308),compressed));
}
