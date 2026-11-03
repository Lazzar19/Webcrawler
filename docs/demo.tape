# Render with: vhs docs/demo.tape  (run from the repo root)
Output docs/demo.gif

Set Shell "bash"
Set FontSize 16
Set Width 1100
Set Height 650
Set Theme "Catppuccin Mocha"
Set TypingSpeed 40ms

Hide
Type "npm install --prefix backend --silent && clear"
Enter
Sleep 8s
Show

Type "# Crawl the local demo site (robots.txt, a 404, a text file, an outside link)"
Enter
Sleep 500ms
Type "node backend/tests/fixtures/demo.js --details"
Enter
Sleep 4s

Type "# Same crawl as JSON, with event trace on stderr"
Enter
Type "node backend/tests/fixtures/demo.js --format json --trace --output result.json"
Enter
Sleep 4s
Type "head -c 400 result.json"
Enter
Sleep 3s
