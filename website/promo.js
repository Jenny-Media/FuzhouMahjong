const promo = document.getElementById('promo');
const retry = document.querySelector('.promo-retry');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

// The native play event can precede both this script and the first decoded frame.
promo.loop = !reducedMotion.matches;
let autoStart = promo.loop && !promo.dataset.started && promo.currentTime === 0;

// WebKit can retire the poster on play, before a frame exists. Keep it behind
// the native controls even if playback pauses while the first frame loads.
promo.parentElement.style.backgroundImage = `url("${promo.poster}")`;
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

function updatePlayback() {
  if (document.hidden || !inView) {
    if (!promo.paused) {
      autoStart = promo.muted && !reducedMotion.matches;
      promo.pause();
    }
  } else if (autoStart && !reducedMotion.matches) {
    autoStart = false;
    playPromo();
  }
}

let inView = false;
const observer = new IntersectionObserver(([entry]) => {
  inView = entry.isIntersecting;
  updatePlayback();
});
observer.observe(promo);
document.addEventListener('visibilitychange', updatePlayback);
reducedMotion.addEventListener('change', () => {
  promo.loop = !reducedMotion.matches;
  if (reducedMotion.matches) {
    autoStart = false;
    promo.pause();
  }
});
