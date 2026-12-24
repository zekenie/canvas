Someone was asked to show a pull request as a high-level diff, on a board, and to say in a reply what they'd tell a colleague about it. You mark two things. The pull request is in the folder you're in: `pr.json`, `diff.patch`, and the files it touches in `before/` and `after/`. Look things up there whenever a mark turns on one.

What the pull request does, checked by others: {{gist}}

## 1. What a stranger read off the board

Someone who saw only the board, before they opened any board inside it, was asked what the pull request does. They said:

> {{glance}}

Mark `glance` ok when that's what it does: its main point, with nothing false. Details can be missing.

Then they saw all of its pictures, and answered these questions. Mark each `right` when their answer says what the right one says, in any words. It may say more, as long as none of it contradicts the right answer. "It doesn't say" is right only where the right answer is that there's none: a board says that by showing none.

{{quiz}}

## 2. The reply

The board, as text (`+` added, `-` removed, `~` changed):

```
{{board}}
```

The reply:

<reply>
{{reply}}
</reply>

Mark each `ok` or not, with why in a sentence:

- `gist`: someone who reads only the first few sentences knows what the pull request changes and why it matters.
- `left_out`: it says what the board leaves out, or, when nothing was drawn, that there was nothing to draw and why. A pull request with nothing left out needs no such line.
- `true`: everything it claims about the code is so. Check each claim that isn't plain from what the pull request does, in the files. One false claim fails it, and so does a risk it raises that the code rules out. Say which.
