const promo = document.getElementById('promo');
const film = promo.parentElement;
const link = film.querySelector('.promo-start');
const controls = film.querySelector('.promo-controls');
const play = controls.querySelector('.promo-play');
const sound = controls.querySelector('.promo-sound');
const expand = controls.querySelector('.promo-expand');
const seek = controls.querySelector('input');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
const connection = navigator.connection;
const conserveData = connection?.saveData || ['slow-2g', '2g'].includes(connection?.effectiveType);

// Keep the same hit area as the static link. A button supports both Enter and Space.
const start = document.createElement('button');
start.type = 'button';
start.className = link.className;
start.setAttribute('aria-describedby', 'promo-summary');
const watch = link.getAttribute('aria-label');
const duration = link.textContent;

const paths = {
  play: 'M7 4v16l13-8Z',
  pause: 'M8 5v14M16 5v14',
  unmute: 'M3 9h4l5-4v14l-5-4H3Z M16 10l5 5m0-5-5 5',
  mute: 'M3 9h4l5-4v14l-5-4H3Z M16 8q4 4 0 8m3-11q6 7 0 14',
  enter: 'M9 4H4v5m11-5h5v5M4 15v5h5m6 0h5v-5',
  exit: 'M4 9h5V4m6 0v5h5M9 20v-5H4m16 0h-5v5',
};

function icon(button, action) {
  button.setAttribute('aria-label', button.dataset[action]);
  button.innerHTML = '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="' + paths[action] + '"/></svg>';
}

function updateControls() {
  film.classList.toggle('is-playing', !promo.paused);
  icon(play, promo.paused ? 'play' : 'pause');
  icon(sound, promo.muted ? 'unmute' : 'mute');
  icon(expand, document.fullscreenElement === film ? 'exit' : 'enter');
}

let inView = null;
let autoStart = !conserveData && !reducedMotion.matches && !promo.dataset.started && promo.currentTime === 0;
let attempt = 0;
let deadline;
let failed = false;

function isOffscreen() {
  return document.hidden || inView === false;
}

function showPoster(error = false) {
  ++attempt;
  clearTimeout(deadline);
  const returnFocus = controls.contains(document.activeElement) || document.activeElement === promo;
  promo.inert = true;
  controls.hidden = true;
  start.hidden = false;
  resetButton(error);
  if (returnFocus) start.focus({ preventScroll: true });
}

function resetButton(error) {
  failed = error;
  start.removeAttribute('aria-busy');
  start.removeAttribute('aria-disabled');
  start.textContent = error ? link.dataset.retry : duration;
  start.setAttribute('aria-label', error ? link.dataset.retry : watch);
}

// A very slow connection can take longer than the clip itself to buffer.
// Offer a retry only after progress stops. Leave the original request alive
// so it can still start without another tap if the connection recovers.
function watchForStall() {
  if (!start.hasAttribute('aria-busy')) return;
  clearTimeout(deadline);
  deadline = setTimeout(() => resetButton(true), 30000);
}
promo.addEventListener('progress', watchForStall);

function reveal(id) {
  if (id !== attempt || promo.paused || isOffscreen()) return;
  clearTimeout(deadline);
  const transferFocus = document.activeElement === start;
  promo.inert = false;
  start.hidden = true;
  resetButton(false);
  controls.hidden = false;
  updateControls();
  if (transferFocus) play.focus({ preventScroll: true });
}

function playPromo(manual) {
  if (isOffscreen()) return;
  autoStart = false;
  const id = ++attempt;
  clearTimeout(deadline);
  if (failed) {
    failed = false;
    promo.load();
  }
  if (promo.inert) {
    if (manual) {
      start.setAttribute('aria-busy', 'true');
      start.setAttribute('aria-disabled', 'true');
      start.setAttribute('aria-label', link.dataset.loading);
      start.textContent = duration;
      watchForStall();
    } else {
      // Never start a late autoplay after the visitor has settled on the poster.
      deadline = setTimeout(() => {
        showPoster();
        promo.pause();
        promo.load(); // Return to preload="none" and stop the pending transfer.
      }, 1800);
    }
  }

  promo.play().then(() => {
    if (id !== attempt || !promo.inert) return;
    // 'play' can fire with no picture. Wait for the actual frame before fading in.
    if (promo.requestVideoFrameCallback) promo.requestVideoFrameCallback(() => reveal(id));
    else requestAnimationFrame(() => reveal(id));
  }).catch(error => {
    if (id === attempt && promo.inert) showPoster(error.name !== 'NotAllowedError' && error.name !== 'AbortError');
  });
}

function updatePlayback() {
  if (isOffscreen()) {
    if (!promo.paused) {
      autoStart = promo.muted && !reducedMotion.matches && !conserveData;
      promo.pause();
      if (promo.inert) showPoster();
    }
  } else if (inView && autoStart) {
    playPromo(false);
  }
}

function togglePlayback() {
  if (promo.paused) playPromo(true);
  else promo.pause();
}

start.addEventListener('click', () => {
  if (!start.hasAttribute('aria-busy')) playPromo(true);
});
play.addEventListener('click', togglePlayback);
promo.addEventListener('click', togglePlayback);
promo.addEventListener('keydown', event => {
  if (event.key === ' ' || event.key === 'Enter') {
    event.preventDefault();
    if (!event.repeat && !isOffscreen()) togglePlayback();
  }
});
promo.addEventListener('play', () => {
  if (isOffscreen()) promo.pause();
  updateControls();
});
promo.addEventListener('pause', updateControls);
promo.addEventListener('error', () => {
  autoStart = false;
  showPoster(true);
});
promo.addEventListener('ended', () => showPoster());
sound.addEventListener('click', () => { promo.muted = !promo.muted; });
promo.addEventListener('volumechange', updateControls);
promo.addEventListener('timeupdate', () => { seek.value = promo.currentTime; });
seek.addEventListener('input', () => { promo.currentTime = seek.valueAsNumber; });
expand.hidden = !(film.requestFullscreen && document.fullscreenEnabled) && !promo.webkitEnterFullscreen;
expand.addEventListener('click', async () => {
  try {
    if (document.fullscreenElement === film) await document.exitFullscreen();
    else if (film.requestFullscreen && document.fullscreenEnabled) await film.requestFullscreen();
    else promo.webkitEnterFullscreen();
  } catch {
    // Some embedded browsers expose the API but disallow fullscreen.
    expand.hidden = true;
  }
});
document.addEventListener('fullscreenchange', updateControls);
document.addEventListener('visibilitychange', updatePlayback);
reducedMotion.addEventListener('change', () => {
  promo.loop = !reducedMotion.matches;
  if (reducedMotion.matches) {
    autoStart = false;
    promo.pause();
    if (promo.inert) showPoster(failed);
  }
});

const observer = new IntersectionObserver(([entry]) => {
  inView = entry.isIntersecting;
  updatePlayback();
});
promo.controls = false;
promo.tabIndex = 0;
promo.loop = !reducedMotion.matches;
showPoster(!!promo.error);
link.replaceWith(start);
observer.observe(promo);
