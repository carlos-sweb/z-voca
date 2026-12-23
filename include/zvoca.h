#ifndef ZVOCA_H
#define ZVOCA_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Owned UTF-8 string returned by zvoca_* allocating functions.
 * - On error / OOM: ptr == NULL, len == 0.
 * - On valid empty string: ptr != NULL (static sentinel), len == 0.
 * Release with zvoca_str_free(). */
typedef struct {
    const char *ptr;
    size_t len;
} zvoca_str_t;

/* Owned array of UTF-8 strings (chars, graphemes, split, split_regex, words).
 * - On OOM: items == NULL, len == 0.
 * - On valid empty list: items != NULL (static sentinel), len == 0.
 * Release with zvoca_str_list_free(). */
typedef struct {
    const zvoca_str_t *items;
    size_t len;
} zvoca_str_list_t;

/* Owned array of Unicode scalar codepoints (codePoints).
 * - On OOM: items == NULL, len == 0.
 * - On valid empty list: items != NULL (static sentinel), len == 0.
 * Release with zvoca_u32_list_free(). */
typedef struct {
    const uint32_t *items;
    size_t len;
} zvoca_u32_list_t;

typedef enum {
    ZVOCA_ARG_STRING  = 0,
    ZVOCA_ARG_INTEGER = 1,
    ZVOCA_ARG_FLOAT   = 2,
    ZVOCA_ARG_BOOL    = 3
} zvoca_arg_kind_t;

typedef struct {
    uint32_t kind; /* zvoca_arg_kind_t */
    const char *str_ptr;
    size_t str_len;
    int64_t int_val;
    double float_val;
    bool bool_val;
} zvoca_format_arg_t;

/* Predicate callback for zvoca_count_where.
 * Setting *out_abort = true stops iteration immediately. */
typedef bool (*zvoca_pred_fn)(void *user_ctx, const char *cp_ptr, size_t cp_len, bool *out_abort);

/* Stable C-ABI v1 error codes (written to optional out_err when non-NULL). */
#define ZVOCA_ERR_OK                  0u
#define ZVOCA_ERR_OUT_OF_MEMORY       1u
#define ZVOCA_ERR_INVALID_COUNT       2u
#define ZVOCA_ERR_INVALID_FORMAT      3u
#define ZVOCA_ERR_UNKNOWN_CONVERSION  4u
#define ZVOCA_ERR_NOT_ENOUGH_ARGS     5u
#define ZVOCA_ERR_INVALID_WIDTH       6u
#define ZVOCA_ERR_INVALID_ARG_TYPE    7u
#define ZVOCA_ERR_INVALID_CODEPOINT   8u
#define ZVOCA_ERR_OVERFLOW            9u

/* --- Lifecycle & ABI --- */
uint32_t zvoca_abi_version(void);
const char *zvoca_version(void);
void zvoca_str_free(zvoca_str_t s);
void zvoca_str_list_free(zvoca_str_list_t list);
void zvoca_u32_list_free(zvoca_u32_list_t list);

/* --- Case (9) --- */
zvoca_str_t zvoca_camel_case(const char *s, size_t len);
zvoca_str_t zvoca_capitalize(const char *s, size_t len, bool rest_to_lower);
zvoca_str_t zvoca_decapitalize(const char *s, size_t len);
zvoca_str_t zvoca_kebab_case(const char *s, size_t len);
zvoca_str_t zvoca_lower_case(const char *s, size_t len);
zvoca_str_t zvoca_snake_case(const char *s, size_t len);
zvoca_str_t zvoca_swap_case(const char *s, size_t len);
/* no_split_items == NULL => no custom no-split exceptions. */
zvoca_str_t zvoca_title_case(const char *s, size_t len, const zvoca_str_t *no_split_items, size_t no_split_len);
zvoca_str_t zvoca_upper_case(const char *s, size_t len);

/* --- Chop (10) --- */
zvoca_str_t zvoca_char_at(const char *s, size_t len, int64_t pos);
/* Returns true and writes *out_cp if a codepoint exists at UTF-16 index pos. */
bool zvoca_code_point_at(const char *s, size_t len, int64_t pos, uint32_t *out_cp);
zvoca_str_t zvoca_first(const char *s, size_t len, bool has_n, size_t n);
zvoca_str_t zvoca_grapheme_at(const char *s, size_t len, bool has_pos, size_t pos);
zvoca_str_t zvoca_last(const char *s, size_t len, bool has_n, size_t n);
/* end_ptr == NULL => default "..."; non-NULL ("", 0) => explicit empty suffix. */
zvoca_str_t zvoca_prune(const char *s, size_t len, size_t max_len, const char *end_ptr, size_t end_len);
zvoca_str_t zvoca_slice(const char *s, size_t len, int64_t start, bool has_end, int64_t end);
zvoca_str_t zvoca_substr(const char *s, size_t len, int64_t start, bool has_len, size_t sub_len);
zvoca_str_t zvoca_substring(const char *s, size_t len, int64_t start, bool has_end, int64_t end);
/* end_ptr == NULL => default "..."; non-NULL ("", 0) => explicit empty suffix. */
zvoca_str_t zvoca_truncate(const char *s, size_t len, size_t max_len, const char *end_ptr, size_t end_len);

/* --- Count (5) --- */
size_t zvoca_count(const char *s, size_t len);
size_t zvoca_count_graphemes(const char *s, size_t len);
size_t zvoca_count_substrings(const char *s, size_t len, const char *sub, size_t sub_len);
size_t zvoca_count_where(const char *s, size_t len, zvoca_pred_fn pred, void *user_ctx, bool *out_aborted);
/* pat_ptr == NULL => default word splitter. */
size_t zvoca_count_words(const char *s, size_t len, const char *pat_ptr, size_t pat_len, uint32_t *out_err);

/* --- Escape (3) --- */
zvoca_str_t zvoca_escape_html(const char *s, size_t len);
zvoca_str_t zvoca_escape_regexp(const char *s, size_t len);
zvoca_str_t zvoca_unescape_html(const char *s, size_t len);

/* --- Format (sprintf / vprintf) --- */
zvoca_str_t zvoca_sprintf(const char *fmt, size_t fmt_len, const zvoca_format_arg_t *args, size_t argc, uint32_t *out_err);

/* --- Index (3) --- */
int64_t zvoca_index_of(const char *s, size_t len, const char *sub, size_t sub_len, bool has_pos, int64_t pos);
int64_t zvoca_last_index_of(const char *s, size_t len, const char *sub, size_t sub_len, bool has_pos, int64_t pos);
int64_t zvoca_search(const char *s, size_t len, const char *pat, size_t pat_len, uint32_t *out_err);

/* --- Manipulate (17) --- */
zvoca_str_t zvoca_insert(const char *s, size_t len, const char *to_ins, size_t to_ins_len, size_t pos);
zvoca_str_t zvoca_latinise(const char *s, size_t len);
/* pad_ptr == NULL => default " "; non-NULL ("", 0) => explicit empty pad. */
zvoca_str_t zvoca_pad(const char *s, size_t len, size_t target_len, const char *pad_ptr, size_t pad_len);
zvoca_str_t zvoca_pad_left(const char *s, size_t len, size_t target_len, const char *pad_ptr, size_t pad_len);
zvoca_str_t zvoca_pad_right(const char *s, size_t len, size_t target_len, const char *pad_ptr, size_t pad_len);
zvoca_str_t zvoca_repeat(const char *s, size_t len, int64_t times, uint32_t *out_err);
zvoca_str_t zvoca_replace(const char *s, size_t len, const char *pat, size_t pat_len, const char *repl, size_t repl_len);
zvoca_str_t zvoca_replace_all(const char *s, size_t len, const char *pat, size_t pat_len, const char *repl, size_t repl_len);
zvoca_str_t zvoca_reverse(const char *s, size_t len);
zvoca_str_t zvoca_reverse_grapheme(const char *s, size_t len);
zvoca_str_t zvoca_slugify(const char *s, size_t len);
/* repl_ptr == NULL => no replacement inserted. */
zvoca_str_t zvoca_splice(const char *s, size_t len, size_t start, bool has_del, size_t del_count, const char *repl_ptr, size_t repl_len);
zvoca_str_t zvoca_tr(const char *s, size_t len, const char *from, size_t from_len, const char *to, size_t to_len);
/* ws_ptr == NULL => default Unicode whitespace; non-NULL ("", 0) => explicit empty set (no-op). */
zvoca_str_t zvoca_trim(const char *s, size_t len, const char *ws_ptr, size_t ws_len);
zvoca_str_t zvoca_trim_left(const char *s, size_t len, const char *ws_ptr, size_t ws_len);
zvoca_str_t zvoca_trim_right(const char *s, size_t len, const char *ws_ptr, size_t ws_len);
/* nl_ptr == NULL => default "\n". */
zvoca_str_t zvoca_word_wrap(const char *s, size_t len, bool has_width, size_t width, const char *nl_ptr, size_t nl_len, bool has_cut, bool cut);

/* --- Query (12) --- */
bool zvoca_ends_with(const char *s, size_t len, const char *end, size_t end_len, bool has_pos, int64_t pos);
bool zvoca_includes(const char *s, size_t len, const char *sub, size_t sub_len, bool has_pos, int64_t pos);
bool zvoca_is_alpha(const char *s, size_t len);
bool zvoca_is_alpha_digit(const char *s, size_t len);
bool zvoca_is_blank(const char *s, size_t len);
bool zvoca_is_digit(const char *s, size_t len);
bool zvoca_is_empty(const char *s, size_t len);
bool zvoca_is_lower_case(const char *s, size_t len);
bool zvoca_is_numeric(const char *s, size_t len);
bool zvoca_is_upper_case(const char *s, size_t len);
bool zvoca_matches(const char *s, size_t len, const char *pat, size_t pat_len, uint32_t *out_err);
bool zvoca_starts_with(const char *s, size_t len, const char *prefix, size_t prefix_len, bool has_pos, int64_t pos);

/* --- Split (6) --- */
zvoca_str_list_t zvoca_chars(const char *s, size_t len);
zvoca_u32_list_t zvoca_code_points(const char *s, size_t len);
zvoca_str_list_t zvoca_graphemes(const char *s, size_t len);
/* sep_ptr == NULL => null separator (returns [s]); non-NULL ("", 0) => split by UTF-16 code units. */
zvoca_str_list_t zvoca_split(const char *s, size_t len, const char *sep_ptr, size_t sep_len, bool has_limit, size_t limit);
zvoca_str_list_t zvoca_split_regex(const char *s, size_t len, const char *pat, size_t pat_len, bool has_limit, size_t limit);
/* pat_ptr == NULL => default word splitter. */
zvoca_str_list_t zvoca_words(const char *s, size_t len, const char *pat_ptr, size_t pat_len);

/* --- Strip (2) --- */
zvoca_str_t zvoca_strip_bom(const char *s, size_t len);
/* allowed_ptr == NULL => no allowed tags filter. */
zvoca_str_t zvoca_strip_tags(const char *s, size_t len, const char *allowed_ptr, size_t allowed_len);

#ifdef __cplusplus
}
#endif

#endif /* ZVOCA_H */
