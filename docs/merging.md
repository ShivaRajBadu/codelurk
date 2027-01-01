# Merging a pull request

What we merge becomes ours, but only if it was signed: [CONTRIBUTOR-AGREEMENT.md](../CONTRIBUTOR-AGREEMENT.md). GitHub can’t check that
for us, so these steps are done by hand. Only typos and broken links don’t need them.

1. **Is it signed?** Everybody who wrote one of the commits has typed their full name below the sentence, in the pull request or in a
   comment, and not before the last commit. If somebody hasn’t, answer with this:

   > Thank you! Before we can merge this, please read the [contributor agreement](https://github.com/ShivaRajBadu/codelurk/blob/v0.4.0/CONTRIBUTOR-AGREEMENT.md) and post the sentence at its end here, with your full name and country. In short: what we merge belongs to CodeLurk afterwards. Your name stays on it, and you may use your own code however you like. If you’d rather not, that’s fine too. Then we’ll take the idea and write it ourselves.

2. **Keep a copy of the signature,** in a private place outside this repository. Comments can be changed and deleted later.

   ```sh
   n=12; copies=~/Documents/codelurk-signed; mkdir -p $copies
   gh pr view $n --json number,url,title,body,author,commits,files,comments,reviews,headRefOid,mergedAt > $copies/$n.json
   gh api --paginate repos/ShivaRajBadu/codelurk/issues/$n/comments > $copies/$n-comments.json
   ```

3. **Merge it as one commit,** and name the signature in its message. Leave out the @, or GitHub writes to that person each time the
   commit turns up somewhere.

   ```text
   Copyright-assigned-by: their-github-name (agreement 1.0, <link to the pull request or comment>)
   ```

4. **Say that you accept it,** as a comment: “Merged, and accepted under the contributor agreement 1.0.” Then lock the conversation
   (`gh pr lock $n`) and do step 2 once more.

Until somebody has signed, nothing of theirs belongs in `main`, also not “just for now”.
