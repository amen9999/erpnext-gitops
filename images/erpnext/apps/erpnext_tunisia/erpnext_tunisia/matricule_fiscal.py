"""Tunisian tax ID (matricule fiscal), for example 1234567A/A/M/000.

- 7 digits and a control letter (I, O and U are never used)
- VAT code: A, B, D, N or P
- category: C, E, M, N or P
- establishment number: 000 for the head office

This module does not import frappe, so it can be tested without a bench.
"""

import re

_PATTERN = re.compile(r"(\d{7}[A-HJ-NP-TV-Z])(?:([ABDNP])([CEMNP])(\d{3}))?")
_SEPARATORS = re.compile(r"[\s/.\-]")


def normalize(value: str) -> str | None:
    """Return the ID in its usual form, or None if the format is not valid.

    The short form (digits and control letter only) is accepted too.
    """
    match = _PATTERN.fullmatch(_SEPARATORS.sub("", value).upper())
    if not match:
        return None
    return "/".join(part for part in match.groups() if part)
