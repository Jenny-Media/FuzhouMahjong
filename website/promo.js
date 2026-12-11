const promo = document.getElementById('promo');
const cover = document.querySelector('.promo-cover');
const retry = cover.querySelector('button');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

// The native play event can precede both this script and the first decoded frame.
promo.loop = !reducedMotion.matches;
let autoStart = promo.loop && !promo.dataset.started && promo.currentTime === 0;

// WebKit can remove the native poster before the first frame arrives.
cover.style.backgroundImage = `url("${promo.poster}")`;
function updateCover() {
  const failed = !!promo.error;
  const loading = !promo.paused && promo.readyState < promo.HAVE_CURRENT_DATA;
  cover.hidden = !failed && !loading;
  retry.hidden = !failed;
  promo.inert = failed;
  if (failed) autoStart = false;
}
for (const event of ['play', 'pause', 'loadeddata', 'playing', 'error']) {
  promo.addEventListener(event, updateCover);
}
updateCover();

function playPromo() {
  // Autoplay policy can reject play(). Media failures fire the error event.
  promo.play().catch(() => {});
}

retry.addEventListener('click', () => {
  promo.load();
  updateCover();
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
