// Compiles the shaders in list.json before the app first draws with them, so
// that drawing does not stop for 50-120 ms at each new one. Chrome keeps
// compiled shaders by their source, so the renderer finds them ready. Nothing
// is drawn, and nothing here reaches the app. index.html decides when this
// runs; docs/agents/web.md has the off switch and how to record the list.
const LIMIT_MS = 10000;
// The first few take 3-5 ms from the browser's store and 40 ms or more when
// they are compiled. With a full store there is no hurry, and working through
// the list would hold up the app's first picture.
const STORED_MS = 30;
const AFTER_START_MS = 8000;
const AT_ONCE = 4;

onmessage = async ({ data: id }) => {
  let gl;
  const finish = (result) => {
    try { gl?.getExtension('WEBGL_lose_context')?.loseContext(); } catch (_) { /* Already gone. */ }
    postMessage(result);
    close();
  };
  let list;
  try {
    // Asked anew each time: the site answers 204 while the switch is off.
    const response = await fetch('list.json', { cache: 'no-cache' });
    list = response.status === 200 ? await response.json() : null;
  } catch (_) { /* Offline, or an old server's page instead of the list. */ }
  // During a deploy the page and the list can differ: leave it to a later visit.
  if (list?.id !== id) return finish('later');
  try {
    // No context at all on a software renderer.
    gl = new OffscreenCanvas(1, 1).getContext('webgl2', {
      alpha: true, depth: true, stencil: true, antialias: false, failIfMajorPerformanceCaveat: true,
    });
    const parallel = gl?.getExtension('KHR_parallel_shader_compile');
    if (!parallel) return finish('done');
    for (const name of list.extensions) gl.getExtension(name);
    const begin = performance.now();
    let end = begin + LIMIT_MS;
    let width = AT_ONCE;
    const running = [];
    let next = 0;
    const step = () => {
      try {
        if (gl.isContextLost() || performance.now() > end) return finish('done');
        for (let i = running.length - 1; i >= 0; i--) {
          // Never ask for the result itself: that would wait for it.
          if (!gl.getProgramParameter(running[i], parallel.COMPLETION_STATUS_KHR)) continue;
          gl.deleteProgram(running[i]);
          running.splice(i, 1);
        }
        // The first few must all be back before anything else starts.
        if (next === AT_ONCE && running.length) return setTimeout(step, 4);
        if (next === AT_ONCE && width > 1 && performance.now() - begin < STORED_MS) {
          width = 1;
          end += AFTER_START_MS;
          return setTimeout(step, AFTER_START_MS);
        }
        while (running.length < width && next < list.programs.length) {
          const { shaders, attributes } = list.programs[next++];
          const program = gl.createProgram();
          for (const index of shaders) {
            const source = list.shaders[index];
            const shader = gl.createShader(source.includes('gl_Position') ? gl.VERTEX_SHADER : gl.FRAGMENT_SHADER);
            gl.shaderSource(shader, source);
            gl.compileShader(shader);
            gl.attachShader(program, shader);
            gl.deleteShader(shader);
          }
          attributes.forEach((name, location) => gl.bindAttribLocation(program, location, name));
          gl.linkProgram(program);
          running.push(program);
        }
        if (running.length) setTimeout(step, 4);
        else finish('done');
      } catch (_) { finish('done'); }
    };
    step();
  } catch (_) { finish('done'); }
};
