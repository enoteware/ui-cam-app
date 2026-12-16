const copy = document.getElementById("copy");
const code = document.getElementById("install-code");
if (copy && code && navigator.clipboard) {
  copy.hidden = false;
  copy.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(code.textContent);
      copy.textContent = "Copied";
    } catch {
      const selection = window.getSelection();
      if (selection) {
        const range = document.createRange();
        range.selectNodeContents(code);
        selection.removeAllRanges();
        selection.addRange(range);
      }
      copy.textContent = "Commands selected";
    }
    setTimeout(() => { copy.textContent = "Copy commands"; }, 2500);
  });
}
