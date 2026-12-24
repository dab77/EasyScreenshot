(function () {
  var countEl = document.getElementById("download-count");
  if (!countEl) {
    return;
  }
  fetch("downloads.json", { cache: "no-store" })
    .then(function (response) {
      return response.ok ? response.json() : null;
    })
    .then(function (data) {
      if (!data || typeof data.downloads !== "number") {
        return;
      }
      countEl.textContent = "(" + data.downloads + ")";
      countEl.hidden = false;
    })
    .catch(function () {});
})();
