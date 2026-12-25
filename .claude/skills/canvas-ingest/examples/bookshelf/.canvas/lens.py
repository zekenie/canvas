"""The bookshelf's lens: the default lens's picture of its packages and files, with its bands named.

The root holds the packages as cards in two bands, the apps over the library they share, and the board of the types at the bottom. A
package's board holds its files as notes in frames by folder, and which file uses which as arrows (a use of a file on another
board is a pill). That much is the default lens's, given the bands, and so is its typing: each file's note (`file:<path>`) is a
File, with its path and how many lines it has as values, so "which files have grown long?" and "what is under routes/?" are canvas
queries, and each package's card is a Module, whose `files` and `lines` are formulas that count and add up its Files.

What its conventions don't read: a folder the default lens draws as one note (past 4,000 files, the deepest folders first) is
no file but a Folder, with its own files and lines. Which file uses which is the default lens's arrows, untyped.

The rule is the team's decision, named, with its reason and the round it came from. Python 3.9."""
from lenskit import default

# ---- the rules -----------------------------------------------------------------------------------------------------------

# Rule "apps-over-libraries": the root's bands are the apps on top and the library they share below. Why: the team reads
# the code from what runs down to what it is built on; the default lens's bands by import depth called them Level 0 and
# Level 1 (round 1).
BANDS = [("Apps", ["@bookshelf/web", "@bookshelf/api"]), ("Library", ["@bookshelf/shared"])]


def digest(scan, repo):
    return default.digest(scan, repo, bands=BANDS)
