"""Tool-output inspection helpers, kept free of GCP imports so they can be unit-tested.

Why this module exists
----------------------
Model Armor is optimised for natural-language text. Two documented limits matter
for tool results (Google Cloud, Model Armor quotas and system limits):

* Prompt-injection / jailbreak detection only analyses a bounded window of the
  payload (about 2K tokens). Text placed after that window may not be analysed.
* Recall is lower on structured data such as JSON, by design.

So instead of sending ``json.dumps(tool_response)`` in one call, we:

1. extract every string value from the tool result (keys and numbers are ignored),
2. split long strings into overlapping chunks well below the detection window,
3. scan every chunk, and withhold the whole result if ANY chunk is flagged,
4. fail closed: a scanner error or an oversized result also withholds the result.
"""

from __future__ import annotations

from typing import Callable, Iterator, Optional, Tuple

# Characters, not tokens. 2,000 chars stays under ~2K tokens even for scripts
# that tokenise densely (Arabic, mixed-language text).
CHUNK_SIZE = 2000
CHUNK_OVERLAP = 200  # so an injection split across a boundary is still seen whole
MAX_CHUNKS = 40      # cost / latency ceiling per tool result; above it we fail closed

ALLOW = "ALLOW"
BLOCKED = "TOOL_OUTPUT_BLOCKED"
UNAVAILABLE = "TOOL_OUTPUT_SCAN_UNAVAILABLE"
TOO_LARGE = "TOOL_OUTPUT_TOO_LARGE"

SCAN_UNAVAILABLE_SIGNAL = "SECURITY_SCAN_UNAVAILABLE"

# A scanner takes text and returns (clean_text_or_None, error_or_None),
# the same contract as app.sanitize_with_model_armor.
Scanner = Callable[[str], Tuple[Optional[str], Optional[str]]]


def iter_strings(value) -> Iterator[str]:
    """Yield every non-empty string value inside a nested tool result."""
    if isinstance(value, str):
        if value.strip():
            yield value
    elif isinstance(value, dict):
        for item in value.values():
            yield from iter_strings(item)
    elif isinstance(value, (list, tuple, set)):
        for item in value:
            yield from iter_strings(item)
    # numbers, booleans and None carry no instructions: skip them


def chunk_text(text: str, size: int = CHUNK_SIZE, overlap: int = CHUNK_OVERLAP) -> Iterator[str]:
    """Split text into overlapping windows of at most ``size`` characters."""
    if overlap >= size:
        raise ValueError("overlap must be smaller than size")
    if len(text) <= size:
        yield text
        return
    step = size - overlap
    for start in range(0, len(text), step):
        yield text[start:start + size]
        if start + size >= len(text):
            break


def inspect_tool_output_detailed(tool_response, scan: Scanner, max_chunks: int = MAX_CHUNKS) -> Tuple[str, int]:
    """Return (decision, chunks_scanned) for a whole tool result. Never raises."""
    chunks = [part for text in iter_strings(tool_response) for part in chunk_text(text)]

    if len(chunks) > max_chunks:
        return TOO_LARGE, 0

    for scanned, part in enumerate(chunks, start=1):
        try:
            _, error = scan(part)
        except Exception:
            return UNAVAILABLE, scanned
        if error:
            return (UNAVAILABLE if error == SCAN_UNAVAILABLE_SIGNAL else BLOCKED), scanned

    return ALLOW, len(chunks)


def inspect_tool_output(tool_response, scan: Scanner, max_chunks: int = MAX_CHUNKS) -> str:
    """Return one decision for a whole tool result. Never raises."""
    return inspect_tool_output_detailed(tool_response, scan, max_chunks)[0]
