# Contributing to CodeLurk

CodeLurk can’t edit code. You can, and we’re glad you’re here.

> [!IMPORTANT]
> **Read this first.** When we merge your pull request, what’s in it belongs to CodeLurk, and not to you any more. Your name stays on
> it, and you may use your own code however you like. You agree to that by typing your name in the pull request. Here is the
> [contributor agreement](CONTRIBUTOR-AGREEMENT.md), in plain words. Not your thing? No hard feelings. Send us the idea instead.

## The best contributions have no code in them

- **Something is broken?** [Open an issue](https://github.com/ShivaRajBadu/codelurk/issues/new). Say what you did, what you saw and what
  you expected. Add your version (**CodeLurk > About CodeLurk**), your version of macOS, and a screenshot if it’s about looks.
- **Something is missing?** Tell us what you were trying to do. That helps more than the name of a feature.
- **Something is hard to understand?** Then it’s our fault. Tell us where you got stuck.

There’s nothing to sign for any of this. Please use words rather than code there: code in an issue is yours, so we’d have to write it
again ourselves.

## What we won’t merge

- **Editing.** Not even a little. Not even for typos. It’s the joke, and it’s also the point.
- **Anything that writes to the folder somebody opened.**
- **Anything that makes it slow or heavy.** No packages, no browser in disguise, and nothing that makes people wait.
- **An AI in it, an account or telemetry.** CodeLurk watches the AI. It isn’t one.
- **Linux and Windows**, for now. We’d rather make one app very good than three of them okay.

## Before you write code

Is it more than a small repair? Then open an issue first, so that nobody works for nothing. And please, one thing per pull request.

## Build it and check it

You need a Mac with macOS 13 or later and Apple’s Command Line Tools (`xcode-select --install`). Not the full Xcode.

```sh
git clone https://github.com/ShivaRajBadu/codelurk.git
cd codelurk
scripts/build-app.sh && open dist/CodeLurk.app    # the app
scripts/test.sh                                   # every check
```

The checks use the real window, so you’ll see it for a moment. To run only one part of them, build with `swift build`, and then:

```sh
.build/debug/UIChecks --list
.build/debug/UIChecks --folding
```

## How the code is written

- `Sources/ReaderCore` reads, compares and colours, and knows nothing about windows. `Sources/ReaderUI` is what you see. The checks are in
  `CoreChecks` and `UIChecks`.
- It’s Swift and AppKit, and short. Comments say why, not what, in plain words. So do the texts in the app.
- Every change comes with a check that fails without it.
- If people can see your change, look at it in light and dark, and in a small window.
- If it could cost time or memory, run `scripts/numbers.sh` before and after.

## Did an AI write it?

Probably, and that’s fine. It’s why this app exists. Say which parts, read every line yourself first (we know a good app for that), and
be ready to explain them.

## Signing

The form for pull requests ends with one sentence and a place for your name. That’s all: no other website, no account, no PDF.

- Did several people write it? Then each of them signs in a comment.
- Did you use `gh pr create`, and the form is missing? Copy [the sentence](CONTRIBUTOR-AGREEMENT.md#the-sentence) into a comment.
- Is it only a typo or a broken link? Then there’s nothing to sign.

Your agent may write the code, but it can’t sign for you.

## What happens then

We read it. In CodeLurk, obviously. We may ask for changes, and sometimes we say no to good work because it would make the app bigger
than it should be. If we merge it, it becomes one commit with your name on it.

Thank you for reading this far. Most people would have let their agent do it.
