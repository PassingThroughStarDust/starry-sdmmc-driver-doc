.PHONY: install-mermaid build serve clean

# Requires mdbook-mermaid to be installed.
# Install Mermaid.js and its initialization script for rendering diagrams in the documentation.
# And move the Mermaid.js files to a dedicated 'js' directory, and update the book.toml configuration accordingly.
install-mermaid:
	mdbook-mermaid install .
	mkdir -p theme
	mv -f mermaid.min.js theme/mermaid.min.js
	mv -f mermaid-init.js theme/mermaid-init.js
	# Keep required theme assets present for mdBook hashing.
	touch theme/pagetoc.css theme/pagetoc.js
	sed -i 's#additional-js = \["mermaid.min.js", "mermaid-init.js"\]#additional-js = ["theme/mermaid.min.js", "theme/mermaid-init.js"]#' book.toml

# Build the documentation, ensuring that Mermaid.js is installed and configured correctly.
build: install-mermaid
	mdbook build

# Serve the documentation locally with live reloading, and open it in the default web browser.
serve: install-mermaid
	mdbook serve --open

# Clean up the generated files and the Mermaid.js files.
clean:
	mdbook clean
	rm -f theme/mermaid.min.js theme/mermaid-init.js
