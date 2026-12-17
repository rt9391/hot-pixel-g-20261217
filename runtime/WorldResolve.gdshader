shader_type canvas_item;
render_mode unshaded;
void fragment() {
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
