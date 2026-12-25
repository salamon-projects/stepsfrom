// Marks the links to booking and activity sites (/go/...) as opened from a
// page whose scripts ran, so the server can tell visitors' clicks from those
// of programs that only read the HTML (OutboundClick#marked). The mark is the
// same for everyone. Without JavaScript the links work the same, unmarked.
(function () {
  "use strict";

  document.addEventListener("DOMContentLoaded", function () {
    Array.prototype.forEach.call(document.querySelectorAll('a[href^="/go/"]'), function (link) {
      var href = link.getAttribute("href");
      link.setAttribute("href", href + (href.indexOf("?") === -1 ? "?" : "&") + "marked=1");
    });
  });
})();
