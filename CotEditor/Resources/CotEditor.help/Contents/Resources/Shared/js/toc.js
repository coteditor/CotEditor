/*
Help Script for Table of Contents
 
 CotEditor
 https://coteditor.com
 
 © 2023-2026 1024jp
*/

const directories = window.location.href.split('/').slice(-3)

// insert ToC button
document.addEventListener("DOMContentLoaded", () => {
    const tocButton = document.createElement("a");
    tocButton.className = "toc";
    tocButton.href = "../toc.html";
    
    if (directories.includes("ja.lproj")) {
        tocButton.textContent = "目次";
    } else {
        tocButton.textContent = "Table of Contents";
    }
    document.body.prepend(tocButton);
});
