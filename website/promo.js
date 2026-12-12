const promo = document.getElementById('promo');
const retry = document.querySelector('.promo-retry');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

// The native play event can precede both this script and the first decoded frame.
promo.loop = !reducedMotion.matches;
let autoStart = promo.loop && !promo.dataset.started && promo.currentTime === 0;

function updateFailure() {
  const failed = !!promo.error;
  retry.hidden = !failed;
  promo.inert = failed;
  if (failed) autoStart = false;
}
promo.addEventListener('error', updateFailure);
updateFailure();

function playPromo() {
  // Autoplay policy can reject play(). Media failures fire the error event.
  promo.play().catch(() => {});
}

retry.addEventListener('click', () => {
  promo.load();
  updateFailure();
  promo.focus({ preventScroll: true });
  playPromo();
});

// The first intersection report may arrive after an early press of Play.
let inView = null;
function isOffscreen() {
  return document.hidden || inView === false;
}

function updatePlayback() {
  if (isOffscreen()) {
    if (!promo.paused) {
      autoStart = promo.muted && !reducedMotion.matches;
      promo.pause();
    }
  } else if (inView && autoStart && !reducedMotion.matches) {
    autoStart = false;
    playPromo();
  }
}

const observer = new IntersectionObserver(([entry]) => {
  inView = entry.isIntersecting;
  updatePlayback();
});
observer.observe(promo);
document.addEventListener('visibilitychange', updatePlayback);
// Intercept Space before a focused native control can advance the video.
promo.addEventListener('keydown', event => {
  if (event.key === ' ' && isOffscreen()) event.preventDefault();
}, { capture: true });

// Other playback requests must also respect visibility and keep the previous
// decision about whether to resume when the player scrolls back into view.
promo.addEventListener('play', () => {
  if (isOffscreen()) promo.pause();
});
reducedMotion.addEventListener('change', () => {
  promo.loop = !reducedMotion.matches;
  if (reducedMotion.matches) {
    autoStart = false;
    promo.pause();
  }
});
