// 3D view of the request flow for the Cairo demo page.
// Same nodes and steps as the 2D diagram; only the rendering differs.
import * as THREE from "./vendor/three.module.min.js";

// Night palette: the packets glow against a dark Nile-blue stage.
const COLORS = {
  idle: 0x3a4d74, on: 0x5b9bff, hit: 0xff5a4e, safe: 0x3ccf7a, warn: 0xffa53a,
  node: 0x23345a, tube: 0x33476f,
};
const KIND = { ok: 0x5b9bff, danger: 0xff5a4e, safe: 0x3ccf7a, warn: 0xffa53a };

export function webglAvailable() {
  try {
    const c = document.createElement("canvas");
    return !!(window.WebGLRenderingContext && (c.getContext("webgl2") || c.getContext("webgl")));
  } catch (e) { return false; }
}

export function createScene(container, { nodes, edges, labelFor, subFor, position, iconFor, tagFor }) {
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, powerPreference: "high-performance" });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  container.append(renderer.domElement);
  const labels = document.createElement("div"); labels.className = "labels3d"; container.append(labels);

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(38, 1, 0.1, 100);
  scene.add(new THREE.HemisphereLight(0xbcd0ff, 0x0b1426, 1.6));
  const sun = new THREE.DirectionalLight(0xffffff, 1.1); sun.position.set(4, 9, 6); scene.add(sun);

  const grid = new THREE.GridHelper(24, 24, 0x2c3d63, 0x1d2b48); grid.position.y = -0.26; scene.add(grid);

  // World position of a node: the 2D layout laid flat on the ground.
  const world = id => { const [x, y] = position(id); return new THREE.Vector3((x - 450) / 62, 0, (y - 150) / 34); };

  const nodeMeshes = {};
  const boxGeo = new THREE.BoxGeometry(2.1, 0.5, 0.95);
  const edgeGeo = new THREE.EdgesGeometry(boxGeo);
  const labelEls = {};
  for (const id of Object.keys(nodes)) {
    const mat = new THREE.MeshStandardMaterial({ color: COLORS.node, roughness: 0.5, metalness: 0.1, emissive: 0x000000, transparent: true });
    const mesh = new THREE.Mesh(boxGeo, mat);
    const outline = new THREE.LineSegments(edgeGeo, new THREE.LineBasicMaterial({ color: COLORS.idle }));
    mesh.add(outline);
    const shield = new THREE.Mesh(new THREE.TorusGeometry(0.95, 0.05, 12, 64), new THREE.MeshStandardMaterial({ color: COLORS.hit, emissive: COLORS.hit, emissiveIntensity: 0.8, transparent: true, opacity: 0 }));
    shield.rotation.x = Math.PI / 2; shield.position.y = 0.05; mesh.add(shield);
    scene.add(mesh);
    nodeMeshes[id] = { mesh, mat, outline, shield };
    const el = document.createElement("div"); el.className = "label3d";
    const icon = document.createElement("i"); icon.setAttribute("aria-hidden", "true");
    if (iconFor) icon.innerHTML = iconFor(id); // trusted, static SVG markup from the page
    const txt = document.createElement("div");
    const b = document.createElement("b"); const s = document.createElement("span");
    txt.append(b, s); el.append(icon, txt); labels.append(el); labelEls[id] = { el, b, s };
  }

  // Tubes between nodes arch slightly upwards, so the packet visibly travels.
  const curves = {};
  const curveFor = (a, b) => {
    const key = a + "|" + b;
    if (curves[key]) return curves[key];
    const p = world(a), q = world(b);
    const mid = p.clone().add(q).multiplyScalar(0.5); mid.y = 0.8 + p.distanceTo(q) * 0.08;
    const c = new THREE.QuadraticBezierCurve3(p.clone().setY(0.1), mid, q.clone().setY(0.1));
    curves[key] = c; return c;
  };
  const tubes = {};
  const tubeMat = () => new THREE.MeshStandardMaterial({ color: COLORS.tube, roughness: 0.6, emissive: 0x000000 });
  function layout() {
    for (const [id, n] of Object.entries(nodeMeshes)) n.mesh.position.copy(world(id)).setY(0);
    for (const t of Object.values(tubes)) { scene.remove(t); t.geometry.dispose(); }
    for (const k of Object.keys(curves)) delete curves[k];
    for (const [a, b] of edges) {
      const tube = new THREE.Mesh(new THREE.TubeGeometry(curveFor(a, b), 48, 0.035, 8, false), tubeMat());
      tubes[a + "|" + b] = tube; scene.add(tube);
    }
    for (const id of Object.keys(nodes)) { labelEls[id].b.textContent = labelFor(id); labelEls[id].s.textContent = subFor(id); }
  }
  layout();

  const packet = new THREE.Mesh(new THREE.SphereGeometry(0.22, 32, 16), new THREE.MeshStandardMaterial({ color: KIND.ok, emissive: KIND.ok, emissiveIntensity: 1.6 }));
  const glow = new THREE.PointLight(KIND.ok, 5, 5); packet.add(glow);
  const tag = document.createElement("div"); tag.className = "tag3d"; tag.hidden = true; labels.append(tag);
  packet.visible = false; scene.add(packet);
  let travel = null; // { curve, start, duration }

  function paintNode(id, state) {
    const n = nodeMeshes[id]; if (!n) return;
    const c = { idle: COLORS.idle, on: COLORS.on, hit: COLORS.hit, safe: COLORS.safe }[state] ?? COLORS.idle;
    n.outline.material.color.setHex(c);
    n.mat.emissive.setHex(state === "idle" ? 0x000000 : c);
    n.mat.emissiveIntensity = state === "idle" ? 0 : state === "on" ? 0.18 : 0.45;
    // Only the components involved in this hop stay bright.
    n.mat.opacity = state === "idle" ? 0.32 : 1;
    n.outline.material.transparent = true; n.outline.material.opacity = state === "idle" ? 0.35 : 1;
    n.shield.material.opacity = state === "hit" ? 0.85 : 0;
    labelEls[id].el.dataset.state = state;
  }

  let focus = new THREE.Vector3(), focusTarget = new THREE.Vector3();
  function show(step) {
    for (const id of Object.keys(nodeMeshes)) paintNode(id, "idle");
    for (const t of Object.values(tubes)) { t.material.color.setHex(COLORS.tube); t.material.emissive.setHex(0); }
    paintNode(step.from, "on"); paintNode(step.to, "on");
    if (step.hit) paintNode(step.hit, "hit");
    if (step.safe) paintNode(step.safe, "safe");
    const tube = tubes[step.from + "|" + step.to] || tubes[step.to + "|" + step.from];
    const color = KIND[step.kind] ?? KIND.ok;
    if (tube) { tube.material.color.setHex(color); tube.material.emissive.setHex(color); tube.material.emissiveIntensity = 0.35; }
    packet.material.color.setHex(color); packet.material.emissive.setHex(color); glow.color.setHex(color);
    packet.visible = true;
    tag.hidden = !tagFor; if (tagFor) { tag.textContent = tagFor(step); tag.dataset.kind = step.kind; }
    travel = { curve: curveFor(step.from, step.to), start: performance.now(), duration: reduced ? 1 : 950 };
    focusTarget = world(step.from).add(world(step.to)).multiplyScalar(0.5).multiplyScalar(0.25);
  }

  const v = new THREE.Vector3();
  let raf = 0, running = true;
  function frame(now) {
    raf = requestAnimationFrame(frame);
    if (!running || !container.isConnected || container.offsetParent === null) return;
    const w = container.clientWidth, h = container.clientHeight;
    if (renderer.domElement.width !== Math.floor(w * renderer.getPixelRatio())) { renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix(); }
    // Gentle orbit, easing towards the active hop.
    const angle = reduced ? 0 : Math.sin(now / 6500) * 0.18;
    // Fit the ~13-unit-wide layout to the canvas width, then tilt down ~50 degrees.
    const hfov = 2 * Math.atan(Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)) * camera.aspect);
    const fit = Math.max(11.5, 8.8 / Math.tan(hfov / 2));
    focus.lerp(focusTarget, reduced ? 1 : 0.05);
    camera.position.set(focus.x + Math.sin(angle) * fit * 0.6, fit * 0.85, focus.z + 0.6 + Math.cos(angle) * fit * 0.6);
    camera.lookAt(focus.x, 0, focus.z + 0.6);
    if (travel) {
      const t = Math.min(1, (now - travel.start) / travel.duration);
      const eased = 1 - Math.pow(1 - t, 3);
      packet.position.copy(travel.curve.getPoint(0.12 + eased * 0.76));
    }
    const pulse = 1 + Math.sin(now / 220) * 0.06;
    for (const n of Object.values(nodeMeshes)) if (n.shield.material.opacity > 0) n.shield.scale.setScalar(pulse);
    renderer.render(scene, camera);
    if (packet.visible && !tag.hidden) {
      // Below the packet, so it never covers a component name.
      v.copy(packet.position).project(camera);
      tag.style.transform = `translate(-50%, 18px) translate(${(v.x * 0.5 + 0.5) * w}px, ${(-v.y * 0.5 + 0.5) * h}px)`;
    }
    // HTML labels follow their boxes, so text stays sharp on a projector.
    for (const [id, n] of Object.entries(nodeMeshes)) {
      v.copy(n.mesh.position).setY(0.55).project(camera);
      const el = labelEls[id].el;
      el.style.transform = `translate(-50%, -100%) translate(${(v.x * 0.5 + 0.5) * w}px, ${(-v.y * 0.5 + 0.5) * h}px)`;
    }
  }
  raf = requestAnimationFrame(frame);

  return {
    show,
    relayout: layout,
    pause(p) { running = !p; },
    dispose() { cancelAnimationFrame(raf); renderer.dispose(); renderer.domElement.remove(); labels.remove(); },
  };
}
