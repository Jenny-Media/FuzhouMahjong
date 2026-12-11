const languageSelect = document.querySelector('.language-select');
const languageLinks = document.querySelector('.language-fallback');

languageSelect.addEventListener('change', () => {
  const destination = new URL(languageSelect.value, location.href);
  destination.search = location.search;
  destination.hash = location.hash;
  location.assign(destination);
});

// Back and Forward can restore a previous selection from the page cache.
window.addEventListener('pageshow', () => {
  languageSelect.value = languageSelect.querySelector('[selected]').value;
});

// Leave the links in place if someone is already using them on a slow load.
if (!languageLinks.open && !languageLinks.contains(document.activeElement)) {
  languageLinks.hidden = true;
  languageSelect.hidden = false;
}
