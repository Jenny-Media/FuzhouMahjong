const languageSelect = document.querySelector('.language-select');
const languageLinks = document.querySelector('.language-fallback');

function languageURL(path) {
  const destination = new URL(path, location.href);
  destination.search = location.search;
  destination.hash = location.hash;
  return destination;
}

function restoreLanguage() {
  languageSelect.value = languageSelect.querySelector('[selected]').value;
}

languageSelect.addEventListener('change', () => {
  const destination = languageURL(languageSelect.value);
  // A canceled navigation leaves this document active without another pageshow.
  restoreLanguage();
  location.assign(destination);
});

// Back and Forward can restore a previous selection from the page cache.
window.addEventListener('pageshow', restoreLanguage);

// Touch focus and the synthetic click can both arrive after the finger lifts.
// Keep the original target in place once a pointer has landed on the links.
if (!languageLinks.dataset.engaged && !languageLinks.open && !languageLinks.contains(document.activeElement)) {
  languageLinks.hidden = true;
  languageSelect.hidden = false;
} else {
  const updateLinks = () => {
    for (const link of languageLinks.querySelectorAll('a')) {
      link.href = languageURL(link.href);
    }
  };
  updateLinks();
  window.addEventListener('hashchange', updateLinks);
}
