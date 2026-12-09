"""Taux d'erreur de mots (WER) : python3 wer.py <reference.txt> <hypothese.txt>
Normalisation : minuscules, ponctuation retirée, nombres écrits en chiffres convertis en lettres
(« 15 » et « quinze » comptent pareil), apostrophes unifiées."""
import re
import sys
import unicodedata

UNITES = "zéro un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize".split()
DIZAINES = {2: "vingt", 3: "trente", 4: "quarante", 5: "cinquante", 6: "soixante"}


def en_lettres(n: int) -> str:
    if n < 17:
        return UNITES[n]
    if n < 20:
        return "dix-" + UNITES[n - 10]
    if n < 70:
        d, u = divmod(n, 10)
        if u == 0:
            return DIZAINES[d]
        return DIZAINES[d] + (" et un" if u == 1 else "-" + UNITES[u])
    if n < 80:
        return "soixante" + (" et " if n == 71 else "-") + en_lettres(n - 60)
    if n < 100:
        return "quatre-vingt" + ("s" if n == 80 else "-" + en_lettres(n - 80))
    if n < 1000:
        c, r = divmod(n, 100)
        tete = "cent" if c == 1 else UNITES[c] + " cent"
        return tete + ("" if r == 0 else " " + en_lettres(r))
    m, r = divmod(n, 1000)
    tete = "mille" if m == 1 else en_lettres(m) + " mille"
    return tete + ("" if r == 0 else " " + en_lettres(r))


def normaliser(t: str) -> list[str]:
    t = unicodedata.normalize("NFC", t).lower().replace("’", "'")
    t = re.sub(r"(\d)[\s  ](\d{3})", r"\1\2", t)  # 4 500 -> 4500
    t = re.sub(r"(\d+),(\d+)", lambda m: f"{m.group(1)} {m.group(2)}", t)  # 2,40 -> 2 40
    t = re.sub(r"\d+", lambda m: en_lettres(int(m.group())), t)
    t = t.replace("€", " euros ")
    t = re.sub(r"[^\w'\s-]", " ", t)
    t = t.replace("-", " ").replace("'", " ")
    return t.split()


def wer(ref: list[str], hyp: list[str]) -> float:
    prev = list(range(len(hyp) + 1))
    for i, r in enumerate(ref, 1):
        cur = [i] + [0] * len(hyp)
        for j, h in enumerate(hyp, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (r != h))
        prev = cur
    return prev[-1] / len(ref)


if __name__ == "__main__":
    ref = normaliser(open(sys.argv[1], encoding="utf-8").read())
    hyp = normaliser(open(sys.argv[2], encoding="utf-8").read())
    print(f"WER {wer(ref, hyp) * 100:.1f} % ({len(ref)} mots de référence, {len(hyp)} mots produits)")
