if (window.mermaid) {
    document.addEventListener("DOMContentLoaded", function() {
        var codeBlocks = document.querySelectorAll("pre > code.language-mermaid");
        codeBlocks.forEach(function(codeBlock) {
            var pre = codeBlock.parentNode;
            var div = document.createElement("div");
            div.className = "mermaid";
            div.textContent = codeBlock.textContent;
            pre.replaceWith(div);
        });
        window.mermaid.initialize({ startOnLoad: true });
    });
}
