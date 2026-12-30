// Payment status page (Padlock): reloads the page when the payment's status has changed, so that it
// moves on by itself. Without JavaScript the agent uses "Get payment status" instead.

(function () {
  "use strict";

  const POLL_INTERVAL_MS = 5000;

  const page = document.getElementById("payment-status");
  if (!page) { return; }

  setInterval(function () {
    fetch(page.dataset.pollUrl, { headers: { Accept: "application/json" } })
      .then(function (response) {
        if (!response.ok) { throw new Error("Payment status check failed: " + response.status); }
        return response.json();
      })
      .then(function (data) {
        if (data.status !== page.dataset.status) { window.location.reload(); }
      })
      // A failed check is ignored: the next one tries again
      .catch(function () {});
  }, POLL_INTERVAL_MS);
})();
