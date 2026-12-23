#ifndef TEXWING_CORE_H
#define TEXWING_CORE_H
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

// One serial owner per engine. UTF-8 buffers have an explicit byte length.
typedef struct TWEngine TWEngine;
typedef struct { const uint8_t *ptr; size_t len; } TWText;
typedef struct { TWText name, insert, glyph, detail; size_t rank; } TWHint;
typedef struct { const uint32_t *ptr; size_t len; } TWIndices;
// Severity 0 = pending, 1 = warning, 2 = error. Ranges index the original UTF-16 input.
typedef struct { TWText code; uint32_t severity; size_t location, length; } TWDiagnostic;
typedef struct { TWText text; const TWDiagnostic *diagnostics; size_t count; } TWConversion;

TWEngine *tw_create(bool italic);
void tw_destroy(TWEngine *engine);
size_t tw_count(const TWEngine *engine);
// Hint views live until the engine is destroyed.
TWHint tw_hint(const TWEngine *engine, size_t index);
// The result is valid until the next matching call or engine destruction.
TWIndices tw_matching(TWEngine *engine, const uint8_t *utf8, size_t length);
// Copy text and diagnostics before calling tw_release exactly once on this result.
TWConversion tw_convert(const TWEngine *engine, const uint8_t *utf8, size_t length);
// Same ownership as tw_convert, which defaults to automatic operator spacing.
TWConversion tw_convert_with_spacing(const TWEngine *engine, const uint8_t *utf8, size_t length, bool auto_spacing);
void tw_release(TWConversion result);
#endif
