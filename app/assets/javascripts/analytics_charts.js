// Tooltips for the admin analytics charts (AnalyticsHelper#analytics_column_chart).
// Each column carries its figures in data-tip-title / data-tip-lines; this
// shows them in one tooltip per chart on hover and keyboard focus, in place
// of the browser's own <title> tooltip, which it removes. Without JavaScript
// the <title> tooltips and the table view remain.
(function () {
  "use strict";

  function build(tooltip, column) {
    while (tooltip.firstChild) tooltip.removeChild(tooltip.firstChild);
    var lines = (column.getAttribute("data-tip-lines") || "").split("|");
    lines.forEach(function (line, index) {
      var row = document.createElement("span");
      row.className = index === 0 ? "chart-tooltip__value" : "chart-tooltip__line";
      row.textContent = line;
      tooltip.appendChild(row);
    });
    var heading = document.createElement("span");
    heading.className = "chart-tooltip__heading";
    heading.textContent = column.getAttribute("data-tip-title");
    tooltip.appendChild(heading);
  }

  // Beside the column, inside the plot: to its right on the left half of
  // the chart, to its left on the right half, so it never covers the column.
  function place(tooltip, plot, column) {
    var box = plot.getBoundingClientRect();
    var mark = (column.querySelector(".chart__hit") || column).getBoundingClientRect();
    var gap = 10;
    var left = mark.left - box.left + mark.width + gap;
    if (mark.left - box.left + mark.width / 2 > box.width / 2) {
      left = mark.left - box.left - gap - tooltip.offsetWidth;
    }
    tooltip.style.left = Math.max(0, Math.min(box.width - tooltip.offsetWidth, left)) + "px";
  }

  document.addEventListener("DOMContentLoaded", function () {
    Array.prototype.forEach.call(document.querySelectorAll(".chart__plot"), function (plot) {
      var tooltip = document.createElement("div");
      tooltip.className = "chart-tooltip";
      tooltip.hidden = true;
      tooltip.setAttribute("aria-hidden", "true");
      plot.appendChild(tooltip);

      Array.prototype.forEach.call(plot.querySelectorAll(".chart__col"), function (column) {
        var title = column.querySelector("title");
        if (title) column.removeChild(title);

        function show() {
          build(tooltip, column);
          tooltip.hidden = false;
          place(tooltip, plot, column);
          column.classList.add("is-active");
        }
        function hide() {
          tooltip.hidden = true;
          column.classList.remove("is-active");
        }
        column.addEventListener("pointerenter", show);
        column.addEventListener("pointerleave", hide);
        column.addEventListener("focus", show);
        column.addEventListener("blur", hide);
      });
    });
  });
})();
