"""Who owns what, for a machine where chown is not allowed: a book by inode, and the three calls that read or write it.
A name not in the book is root's, as everything on a new volume is."""
import json, os, sys

BOOK = os.environ["OWNERS"]
try:
    book = json.load(open(BOOK))
except FileNotFoundError:
    book = {}


def key(p, follow=False):
    s = os.stat(p) if follow else os.lstat(p)
    return str(s.st_ino)


cmd, args = sys.argv[1], sys.argv[2:]
if cmd == "who":
    print(book.get(key(args[0]), "0:0"))
elif cmd == "chown":
    flags = [a for a in args if a.startswith("-")]
    owner, *paths = [a for a in args if not a.startswith("-")]
    rc = 0
    for p in paths:
        tree = [p]
        if any("R" in f for f in flags):
            for d, ds, fs in os.walk(p):
                tree += [os.path.join(d, n) for n in ds + fs]
        for q in tree:
            try:
                k = key(q, follow=not any("h" in f for f in flags))
            except FileNotFoundError:
                rc = 1
                continue
            o = owner if ":" in owner else owner + ":" + book.get(k, "0:0").split(":")[1]
            book[k] = o
    json.dump(book, open(BOOK, "w"))
    sys.exit(rc)
elif cmd == "find":
    top, prune, user, group = args[0], set(), None, None
    for a, b in zip(args, args[1:]):
        if a == "-path":
            prune.add(b)
        elif a == "-user":
            user = b
        elif a == "-group":
            group = b

    def wrong(p):
        u, g = book.get(key(p), "0:0").split(":")
        return u != user or (group is not None and g != group)

    def walk(p):
        if p in prune:
            return
        if wrong(p):
            print(p)
            if "-quit" in args:
                sys.exit(0)
        if os.path.isdir(p) and not os.path.islink(p):
            for n in sorted(os.listdir(p)):
                walk(os.path.join(p, n))

    walk(top)
