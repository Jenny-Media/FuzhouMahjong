const promo = document.getElementById('promo');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

// The native play event can precede both this script and the first decoded frame.
promo.loop = !reducedMotion.matches;
let autoStart = promo.loop && !promo.dataset.started && promo.currentTime === 0;
function updatePlayback() {
  if (document.hidden || !inView) {
    if (!promo.paused) {
      autoStart = promo.muted && !reducedMotion.matches;
      promo.pause();
    }
  } else if (autoStart && !reducedMotion.matches) {
    autoStart = false;
    // When the browser blocks autoplay, keep the poster and native controls.
    promo.play().catch(() => {});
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
