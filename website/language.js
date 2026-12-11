const languageSelect = document.querySelector('.language-select');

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
