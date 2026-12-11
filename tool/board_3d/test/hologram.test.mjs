import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3, PerspectiveCamera, Vector3 } from 'three';
import { applyWindowView as applyRawWindowView, cameraHeadMapping, windowPosition, projectWindowPoint, captureWindowView, measureFace, relativePose, stabilizePose, NEUTRAL_POSE } from '../src/hologram-math.ts';

import { DEFAULT_HOLOGRAM_TUNING, HOLOGRAM_TUNING, normalizeHologramTuning } from '../src/hologram-settings.ts';

const viewport = { width: 1440, height: 692 };
const boardBounds = new Box3(new Vector3(-4.43, -.35, -4.43), new Vector3(4.43, .25, 4.43));
const reference = { x: .5, y: .5, span: .12, aspect: 4 / 3 };
const mapping = cameraHeadMapping(reference);
const applyWindowView = (camera, view, pose, strength, custom = mapping) => applyRawWindowView(camera, view, pose, strength, custom);
test('calibration removes the neutral offset', () => {
  assert.ok(Object.values(relativePose(reference, reference)).every((n, i) => Math.abs(n - [0, 0, 1][i]) < 1e-10));
  const offCenter = { ...reference, x: .38, y: .41 };
  assert.ok(Object.values(relativePose(offCenter, offCenter)).every((n, i) => Math.abs(n - [0, 0, 1][i]) < 1e-10));
});
test('eye separation produces inverse relative distance within safe bounds', () => {
  assert.equal(relativePose({ ...reference, span: .16 }, reference).distance, .75);
  assert.equal(relativePose({ ...reference, span: .08 }, reference).distance, 1.5);
  assert.equal(relativePose({ ...reference, span: .001 }, reference).distance, 1.65);
  assert.equal(relativePose({ ...reference, span: 1 }, reference).distance, .65);
});
test('unmirrored webcam movement maps to viewer coordinates', () => {
  const pose = relativePose({ ...reference, x: .4, y: .4 }, reference);
  assert.ok(pose.x > 0 && pose.y > 0);
});
test('iris measurement rejects missing, malformed, and tiny faces', () => {
  assert.equal(measureFace([], 640, 480), null);
  assert.equal(measureFace([{ x: NaN, y: .5, z: 0 }, { x: .5, y: .5, z: 0 }], 640, 480), null);
  assert.equal(measureFace([{ x: .49, y: .5, z: 0 }, { x: .5, y: .5, z: 0 }], 640, 480), null);
  assert.equal(measureFace([{ x: .4, y: .5, z: 0 }, { x: .6, y: .5, z: 0 }], 0, 480), null);
});
test('measurement compensates for face yaw using landmark depth', () => {
  const front = measureFace([{ x: .4, y: .5, z: 0 }, { x: .6, y: .5, z: 0 }], 640, 480);
  const yaw = measureFace([{ x: .45, y: .5, z: 0 }, { x: .55, y: .5, z: Math.sqrt(.03) }], 640, 480);
  assert.ok(Math.abs(front.span - yaw.span) < 1e-10);
});
test('off-axis projection anchors the screen plane across head positions, distance, and aspect ratios', () => {
  for (const aspect of [.5, 1.5, 2.5]) {
    const camera = new PerspectiveCamera(36, aspect, .1, 150);
    camera.position.set(7, 10, 12); camera.lookAt(0, .4, 0); camera.updateMatrixWorld();
    const anchor = new Vector3(0, 0, -12).applyQuaternion(camera.quaternion).add(camera.position);
    const view = captureWindowView(camera, anchor, boardBounds, { width: 692 * aspect, height: 692 });
    const point = new Vector3(1, 1, -12).applyQuaternion(view.rotation).add(view.position);
    const initial = point.clone().project(camera);
    for (const pose of [{ x: .2, y: -.1, distance: .65 }, { x: -.2, y: .2, distance: 1.65 }]) {
      applyWindowView(camera, view, pose, 1.5); camera.updateMatrixWorld();
      const projected = point.clone().project(camera);
      assert.ok(Math.hypot(projected.x - initial.x, projected.y - initial.y) < 1e-10);
      assert.ok(camera.projectionMatrix.elements.every(Number.isFinite));
    }
  }
});
test('neutral hologram exactly matches the symmetric lens', () => {
  const camera = new PerspectiveCamera(36, 1.5, .1, 150);
  const original = camera.projectionMatrix.clone();
  camera.position.set(0, 0, 10);
  applyWindowView(camera, captureWindowView(camera, new Vector3(0, 0, 2), boardBounds, viewport), NEUTRAL_POSE, 1);
  camera.projectionMatrix.elements.forEach((n, i) => assert.ok(Math.abs(n - original.elements[i]) < 1e-10));
});

test('the actual board center stays fixed while the viewer moves in every direction', () => {
  const center = new Vector3(0, .4, 0);
  for (const aspect of [.5, 1.5, 2.5]) {
    const camera = new PerspectiveCamera(36, aspect, .1, 150);
    camera.position.set(10.5, 13.2, 15.5); camera.lookAt(center); camera.updateMatrixWorld();
    const view = captureWindowView(camera, center, boardBounds, viewport);
    for (const x of [-3, 0, 3]) for (const y of [-2, 2]) for (const distance of [.65, 1, 1.65]) {
      applyWindowView(camera, view, { x, y, distance }, 1.5); camera.updateMatrixWorld();
      const screen = center.clone().project(camera);
      assert.ok(Math.hypot(screen.x, screen.y) < 1e-10, 'The board must not follow the head across the screen');
    }
  }
});

test('a normal head lean reveals a subtle new g1 sightline in the correct direction', () => {
  const center = new Vector3(0, .4, 0), knight = new Vector3(2.5, 1.25, 3.5);
  const camera = new PerspectiveCamera(36, 1440 / 692, .1, 150);
  camera.position.set(10.5, 13.2, 15.5); camera.lookAt(center); camera.updateMatrixWorld();
  const view = captureWindowView(camera, center, boardBounds, viewport);
  const neutralSightline = camera.position.clone().sub(knight).normalize();
  const cameraRight = new Vector3(1, 0, 0).applyQuaternion(view.rotation);
  applyWindowView(camera, view, { x: .85, y: 0, distance: 1 }, 1);
  const newSightline = camera.position.clone().sub(knight).normalize();
  const angle = neutralSightline.angleTo(newSightline) * 180 / Math.PI;
  assert.ok(angle > .5 && angle < 6, `A normal lean should change the view gently, got ${angle} degrees`);
  assert.ok(camera.position.clone().sub(view.position).dot(cameraRight) > 0, 'Viewer-right must move the eye to screen-right');
  applyWindowView(camera, view, { x: -.85, y: 0, distance: 1 }, 1);
  assert.ok(camera.position.clone().sub(view.position).dot(cameraRight) < 0);
  assert.ok(camera.quaternion.angleTo(view.rotation) < 1e-7, 'The tracked eye translates; the scene never orbits');
});






test('changing unused canvas width does not change sensitivity for an equally sized board', () => {
  const center = new Vector3(0, .4, 0), camera = new PerspectiveCamera(36, 2, .1, 150);
  camera.position.set(10.5, 13.2, 15.5); camera.lookAt(center);
  const original = captureWindowView(camera, center, boardBounds, { width: 1200, height: 600 });
  camera.aspect = 3; camera.updateProjectionMatrix();
  const wider = captureWindowView(camera, center, boardBounds, { width: 1800, height: 600 });
  assert.ok(Math.abs(original.boardSize.x - wider.boardSize.x) < 1e-10);
  applyWindowView(camera, original, { x: .8, y: 0, distance: 1 }, 1);
  const eye = camera.position.clone();
  applyWindowView(camera, wider, { x: .8, y: 0, distance: 1 }, 1);
  assert.ok(eye.distanceTo(camera.position) < 1e-10);
});

test('the same physical lean is consistent across close and distant webcam framings', () => {
  const near = { x: .5, y: .5, span: .16, aspect: 4 / 3 };
  const far = { ...near, span: .08 };
  const nearPose = relativePose({ ...near, x: .34 }, near);
  const farPose = relativePose({ ...far, x: .42 }, far);
  assert.ok(Math.abs(nearPose.x - farPose.x) < 1e-10);
  assert.ok(Math.abs(nearPose.x - 1) < 1e-10);
});

const contentBounds = new Box3(new Vector3(-4.43, -.35, -4.43), new Vector3(4.43, 2.25, 4.43));
const corners = [];
for (const x of [-4.43, 4.43]) for (const y of [-.35, 2.25]) for (const z of [-4.43, 4.43]) corners.push(new Vector3(x, y, z));





test('tracker noise is suppressed around neutral and around a held offset without creeping', () => {
  for (const held of [NEUTRAL_POSE, { x: .6, y: -.3, distance: 1.2 }]) {
    let stable = { ...held };
    for (let i = 0; i < 1000; i++) {
      stable = stabilizePose({ x: held.x + Math.sin(i) * .012, y: held.y + Math.cos(i) * .012, distance: held.distance + Math.sin(i) * .008 }, stable);
      assert.deepEqual(stable, held);
    }
  }
});

test('deliberate motion stays continuous outside the jitter band and recentering returns exactly to neutral', () => {
  const moved = stabilizePose({ x: .5, y: 0, distance: 1.2 }, NEUTRAL_POSE);
  assert.ok(moved.x > .47 && moved.x < .5);
  const next = stabilizePose({ x: .51, y: 0, distance: 1.21 }, moved);
  assert.ok(Math.abs(next.x - moved.x - .01) < 1e-10);
  assert.deepEqual(stabilizePose(NEUTRAL_POSE, next), NEUTRAL_POSE);
});


test('perspective keeps responding smoothly throughout a full left-to-right lean', () => {
  const center = new Vector3(0, .4, 0), camera = new PerspectiveCamera(36, 1358/754, .1, 150);
  camera.position.set(0, .25, 1).normalize().multiplyScalar(12.6).add(center); camera.lookAt(center);
  const view = captureWindowView(camera, center, boardBounds, { width: 1358, height: 754 }, contentBounds);
  const offsets = Array.from({length: 301}, (_, i) => applyWindowView(camera, view, {x: -3+i*.02, y: 0, distance: 1}, 1).x);
  const deltas = offsets.slice(1).map((n,i) => n-offsets[i]);
  assert.ok(Math.min(...deltas) > Math.max(...deltas) * .15, 'Large leans must not stick at a hard stop');
  for (let i=1; i<deltas.length; i++) assert.ok(Math.abs(deltas[i]-deltas[i-1]) < Math.max(...deltas)*.025, 'No abrupt change in response speed');
  const values = [.5, 1, 2, 3].map(x => applyWindowView(camera, view, {x, y:0, distance:1}, 1).x);
  assert.ok(values[3] > values[0]*3, 'The remaining lean needs useful perspective after the first small movement');
});

test('vertical and distance movement do not renormalize the sideways eye position', () => {
  const center = new Vector3(0, .4, 0), camera = new PerspectiveCamera(36, 2, .1, 150);
  camera.position.set(0, 4, 13); camera.lookAt(center);
  const view = captureWindowView(camera, center, boardBounds, viewport, contentBounds);
  const expected = applyWindowView(camera, view, {x: 1.5, y:0, distance:1}, 1).x;
  for (const y of [-4, -.5, 0, .5, 4]) for (const distance of [.65, .85, 1, 1.65]) {
    const actual = applyWindowView(camera, view, {x: 1.5, y, distance}, 1).x;
    assert.ok(Math.abs(actual-expected) < 1e-10, 'One axis must not steal movement from another');
  }
});

test('head tracking and diagnostics retain movement beyond the old three-eye cutoff', () => {
  const baseline = {...reference, span:.07};
  const three = relativePose({...baseline,x:.29},baseline);
  const four = relativePose({...baseline,x:.22},baseline);
  assert.ok(four.x > three.x && Math.abs(four.x - 4) < 1e-10);
  assert.ok(relativePose({...baseline,x:.08},baseline).x>=6-1e-10);
  const far = {...reference, span:.025};
  assert.ok(relativePose({...far,x:.08},far).x>cameraHeadMapping(far).halfRange-.01);
});


test('auto head range derives from the calibrated camera framing', () => {
  const close = cameraHeadMapping(reference), far = cameraHeadMapping({...reference, span: reference.span/2});
  assert.ok(Math.abs(far.halfRange-close.halfRange*2)<1e-10);
  const offCenter = cameraHeadMapping({...reference,x:.35});
  assert.equal(offCenter.halfRange,close.halfRange,'Off-center calibration must not amplify sensitivity');
});

test('crossing the displayed g1 position reveals the opposite side at desktop, mobile and close zoom', () => {
  const center = new Vector3(0,.4,0), knight = new Vector3(2.5,1.25,3.5);
  for(const size of [viewport,{width:390,height:500},{width:2560,height:900}]) for(const radius of [11,18.7,30]) {
    const camera = new PerspectiveCamera(36,size.width/size.height,.1,150);
    camera.position.set(0,.25,1).normalize().multiplyScalar(radius).add(center);camera.lookAt(center);
    const view=captureWindowView(camera,center,boardBounds,size,contentBounds);
    const neutral=windowPosition(view,applyWindowView(camera,view,NEUTRAL_POSE,1));
    assert.ok(neutral.knightAngle<0);
    const crossed=windowPosition(view,applyWindowView(camera,view,{x:mapping.halfRange*1.1,y:0,distance:1},1));
    camera.updateMatrixWorld();
    assert.ok(crossed.knightAngle>5,'Moving past the board edge must show the right side of g1');
    assert.ok(camera.position.x>knight.x);
    assert.ok(crossed.x>crossed.knightX && crossed.fromRight>0);
    assert.ok(Math.hypot(...center.clone().project(camera).toArray().slice(0,2))<1e-10,'Center stays pinned');
    assert.ok(camera.quaternion.angleTo(view.rotation)<1e-7,'No orbit or board rotation');
  }
});

test('edge matching puts the eye exactly at the rendered board edge at any size and distance', () => {
  const center=new Vector3(0,.4,0);
  for(const size of [viewport,{width:390,height:500}]) for(const distance of [.65,1,1.65]) for(const sign of [-1,1]) {
    const camera=new PerspectiveCamera(36,size.width/size.height,.1,150);
    camera.position.set(0,4,13);camera.lookAt(center);
    const view=captureWindowView(camera,center,boardBounds,size,contentBounds);
    const eye=applyWindowView(camera,view,{x:sign*2.4,y:0,distance},1,{halfRange:2.4,source:'edge'});
    const reading=windowPosition(view,eye);
    assert.ok(Math.abs(reading.edgePercent-sign*100)<1e-9);
    assert.ok(Math.abs(sign>0?reading.fromRight:reading.fromLeft)<1e-9);
  }
});

test('diagnostic board-edge pixels agree with the actual rendered projection', () => {
  const center=new Vector3(0,.4,0),camera=new PerspectiveCamera(36,viewport.width/viewport.height,.1,150);
  camera.position.set(10.5,13.2,15.5);camera.lookAt(center);
  const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds);
  const eye=applyWindowView(camera,view,{x:3.6,y:.3,distance:.85},1);
  camera.updateMatrixWorld();
  const reading=windowPosition(view,eye);
  const xs=view.boardPoints.map(p=>p.clone().applyQuaternion(view.rotation).add(view.position).project(camera).x*viewport.width/2);
  assert.ok(Math.abs(reading.left-Math.min(...xs))<1e-8);
  assert.ok(Math.abs(reading.right-Math.max(...xs))<1e-8);
});

test('very small leans stay linear and remain much smaller than full edge crossings', () => {
  const center=new Vector3(0,.4,0),camera=new PerspectiveCamera(36,2,.1,150);
  camera.position.set(0,4,13);camera.lookAt(center);
  const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds);
  const full=applyWindowView(camera,view,{x:mapping.halfRange,y:0,distance:1},1).x;
  for(const x of [.01,.1,.5,1,2,4,6]) {
    const eye=applyWindowView(camera,view,{x,y:0,distance:1},1).x;
    assert.ok(Math.abs(eye/full-x/mapping.halfRange)<1e-10,'No initial jump or lateral saturation');
  }
});

test('extreme poses keep a finite projection, a fixed center and an above-floor camera', () => {
  const center=new Vector3(0,.4,0);
  for(const direction of [new Vector3(0,.25,1),new Vector3(1,.8,1),new Vector3(0,1,.035)]) {
    const camera=new PerspectiveCamera(36,1.5,.1,150);camera.position.copy(direction).normalize().multiplyScalar(11).add(center);camera.lookAt(center);
    const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds);
    for(const x of [-6,6]) for(const y of [-4,4]) for(const distance of [.65,1.65]) {
      applyWindowView(camera,view,{x,y,distance},1.5);camera.updateMatrixWorld();
      assert.ok(camera.position.y>=.3-1e-8);
      assert.ok(camera.projectionMatrix.elements.every(Number.isFinite));
      const anchor=center.clone().project(camera);assert.ok(Math.hypot(anchor.x,anchor.y)<1e-8);
    }
  }
});


test('position and size locks hold the outer frame without changing the g1 sightline', () => {
  const center=new Vector3(0,.4,0);
  for(const size of [viewport,{width:390,height:500}]) for(const direction of [new Vector3(0,.25,1),new Vector3(1,.8,1)]) {
    const camera=new PerspectiveCamera(36,size.width/size.height,.1,150);
    camera.position.copy(direction).normalize().multiplyScalar(18.7).add(center);camera.lookAt(center);
    const view=captureWindowView(camera,center,boardBounds,size,contentBounds);
    for(const pose of [{x:3.6,y:-.3,distance:1},{x:-3,y:1,distance:.7},{x:1,y:-2,distance:1.6}]) {
      const free=applyRawWindowView(camera,view,pose,1,mapping);
      const position=camera.position.clone(),angle=windowPosition(view,free).knightAngle;
      const locked=applyRawWindowView(camera,view,pose,1,mapping,{...DEFAULT_HOLOGRAM_TUNING,positionLock:100,sizeLock:100});camera.updateMatrixWorld();
      const points=view.boardPoints.map(p=>p.clone().applyQuaternion(view.rotation).add(view.position).project(camera));
      const xs=points.map(p=>p.x*size.width/2),ys=points.map(p=>p.y*size.height/2);
      assert.ok(Math.abs(Math.max(...xs)-Math.min(...xs)-view.boardSize.x)<1e-8);
      assert.ok(Math.abs((Math.max(...xs)+Math.min(...xs))/2-view.boardCenterPixels.x)<1e-8);
      assert.ok(Math.abs((Math.max(...ys)+Math.min(...ys))/2-view.boardCenterPixels.y)<1e-8);
      assert.ok(camera.position.distanceTo(position)<1e-10,'Framing must not reduce the eye angle');
      assert.ok(Math.abs(windowPosition(view,locked).knightAngle-angle)<1e-10);
    }
  }
});

test('partial framing locks interpolate continuously', () => {
  const center=new Vector3(0,.4,0),camera=new PerspectiveCamera(36,viewport.width/viewport.height,.1,150);
  camera.position.set(0,4,13);camera.lookAt(center);
  const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds),pose={x:5,y:0,distance:1.1};
  const metrics=[];
  for(const lock of [0,25,50,75,100]) {
    const eye=applyRawWindowView(camera,view,pose,1,mapping,{...DEFAULT_HOLOGRAM_TUNING,positionLock:lock,sizeLock:lock});
    const points=view.boardPoints.map(p=>projectWindowPoint(view,eye,p));
    const xs=points.map(p=>p.x),ys=points.map(p=>p.y);
    metrics.push({widthError:Math.abs(Math.max(...xs)-Math.min(...xs)-view.boardSize.x),centerError:Math.hypot((Math.max(...xs)+Math.min(...xs))/2-view.boardCenterPixels.x,(Math.max(...ys)+Math.min(...ys))/2-view.boardCenterPixels.y)});
  }
  for(let i=1;i<metrics.length;i++) assert.ok(metrics[i].widthError<metrics[i-1].widthError+1e-9&&metrics[i].centerError<metrics[i-1].centerError+1e-9);
});

test('axis and distance response can be disabled independently', () => {
  const camera=new PerspectiveCamera(36,2,.1,150),center=new Vector3(0,.4,0);camera.position.set(0,8,15);camera.lookAt(center);
  const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds),pose={x:2,y:.4,distance:1.4};
  const original=applyRawWindowView(camera,view,pose,1,mapping);
  const flat=applyRawWindowView(camera,view,pose,1,mapping,{...DEFAULT_HOLOGRAM_TUNING,distanceGain:0});
  assert.equal(flat.z,0);assert.equal(flat.x,original.x);assert.equal(flat.y,original.y);
  const vertical=applyRawWindowView(camera,view,pose,1,mapping,{...DEFAULT_HOLOGRAM_TUNING,vertical:0});
  assert.equal(vertical.y,0);assert.equal(vertical.x,original.x);
  const horizontal=applyRawWindowView(camera,view,pose,1,mapping,{...DEFAULT_HOLOGRAM_TUNING,horizontal:0});
  assert.equal(horizontal.x,0);assert.equal(horizontal.y,original.y);
});

test('distance caps and anchor depth remain finite and diagnostics match the adjusted projection', () => {
  const camera=new PerspectiveCamera(36,viewport.width/viewport.height,.1,150),center=new Vector3(0,.4,0);camera.position.set(0,4,13);camera.lookAt(center);
  const view=captureWindowView(camera,center,boardBounds,viewport,contentBounds);
  for(const anchorDepth of [-25,0,25]) for(const distance of [.65,1,1.65]) {
    const tuning={...DEFAULT_HOLOGRAM_TUNING,anchorDepth,distanceGain:.2,closerLimit:1,fartherLimit:3,positionLock:80,sizeLock:60};
    const eye=applyRawWindowView(camera,view,{x:3,y:.5,distance},1.5,mapping,tuning);camera.updateMatrixWorld();
    assert.ok(eye.z>=-view.distance*.01-1e-10&&eye.z<=view.distance*.03+1e-10);
    for(const point of view.boardPoints) {
      const actual=point.clone().applyQuaternion(view.rotation).add(view.position).project(camera);
      const measured=projectWindowPoint(view,eye,point);
      assert.ok(Math.abs(actual.x*viewport.width/2-measured.x)<1e-8);
      assert.ok(Math.abs(actual.y*viewport.height/2-measured.y)<1e-8);
    }
    assert.ok(camera.projectionMatrix.elements.every(Number.isFinite));
  }
});

test('zero jitter filters follow tiny measured changes and tuning rejects invalid numbers', () => {
  const pose={x:.01,y:.005,distance:1.004};
  assert.deepEqual(stabilizePose(pose,NEUTRAL_POSE,{...DEFAULT_HOLOGRAM_TUNING,lateralDeadzone:0,distanceDeadzone:0}),pose);
  const normalized=normalizeHologramTuning({...DEFAULT_HOLOGRAM_TUNING,horizontal:NaN,sizeLock:500,smoothingMs:-1,headRange:0});
  assert.equal(normalized.horizontal,1);assert.equal(normalized.sizeLock,100);assert.equal(normalized.smoothingMs,0);assert.equal(normalized.headRange,0);
  const defaults=normalizeHologramTuning(Object.fromEntries(Object.keys(HOLOGRAM_TUNING).map(key=>[key,Infinity])));
  assert.deepEqual(defaults,DEFAULT_HOLOGRAM_TUNING);
});
