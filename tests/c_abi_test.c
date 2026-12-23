#include "zvoca.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);    \
            return 1;                                                          \
        }                                                                      \
    } while (0)

static bool eq_str(zvoca_str_t s, const char *expected) {
    size_t elen = strlen(expected);
    return s.ptr != NULL && s.len == elen && (elen == 0 || memcmp(s.ptr, expected, elen) == 0);
}

typedef struct {
    size_t calls;
    bool abort_on_x;
} pred_ctx_t;

static bool count_vowels_cb(void *user_ctx, const char *cp_ptr, size_t cp_len, bool *out_abort) {
    pred_ctx_t *ctx = (pred_ctx_t *)user_ctx;
    ctx->calls++;
    if (ctx->abort_on_x && cp_len == 1 && cp_ptr[0] == 'x') {
        *out_abort = true;
        return false;
    }
    if (cp_len != 1) return false;
    char c = cp_ptr[0];
    return c == 'a' || c == 'e' || c == 'i' || c == 'o' || c == 'u';
}

int main(void) {
    /* 1. ABI & Version */
    CHECK(zvoca_abi_version() == 1u);
    CHECK(strcmp(zvoca_version(), "0.4.0") == 0);

    /* 2. Empty sentinels (non-NULL ptr/items with len == 0, distinct from OOM NULL) */
    {
        zvoca_str_t empty = zvoca_camel_case("", 0);
        CHECK(empty.ptr != NULL && empty.len == 0);
        zvoca_str_free(empty);

        /* Required string receiving (NULL, 0) safely treated as "" */
        zvoca_str_t null_req = zvoca_upper_case(NULL, 0);
        CHECK(null_req.ptr != NULL && null_req.len == 0);
        zvoca_str_free(null_req);

        zvoca_str_list_t empty_chars = zvoca_chars("", 0);
        CHECK(empty_chars.items != NULL && empty_chars.len == 0);
        zvoca_str_list_free(empty_chars);

        zvoca_str_list_t empty_words = zvoca_words("", 0, NULL, 0);
        CHECK(empty_words.items != NULL && empty_words.len == 0);
        zvoca_str_list_free(empty_words);

        zvoca_u32_list_t empty_cps = zvoca_code_points("", 0);
        CHECK(empty_cps.items != NULL && empty_cps.len == 0);
        zvoca_u32_list_free(empty_cps);
    }

    /* 3. Strict NULL vs ("", 0) distinction on optional strings */
    {
        /* split("hi", NULL) => ["hi"] vs split("hi", "") => ["h", "i"] */
        zvoca_str_list_t sp_null = zvoca_split("hi", 2, NULL, 0, false, 0);
        CHECK(sp_null.items != NULL && sp_null.len == 1);
        CHECK(eq_str(sp_null.items[0], "hi"));
        zvoca_str_list_free(sp_null);

        zvoca_str_list_t sp_empty = zvoca_split("hi", 2, "", 0, false, 0);
        CHECK(sp_empty.items != NULL && sp_empty.len == 2);
        CHECK(eq_str(sp_empty.items[0], "h"));
        CHECK(eq_str(sp_empty.items[1], "i"));
        zvoca_str_list_free(sp_empty);

        /* trim("  hi  ", NULL) => "hi" vs trim("  hi  ", "") => "  hi  " */
        zvoca_str_t tr_null = zvoca_trim("  hi  ", 6, NULL, 0);
        CHECK(eq_str(tr_null, "hi"));
        zvoca_str_free(tr_null);

        zvoca_str_t tr_empty = zvoca_trim("  hi  ", 6, "", 0);
        CHECK(eq_str(tr_empty, "  hi  "));
        zvoca_str_free(tr_empty);

        /* truncate("hello world", 7, NULL) => "hell..." vs truncate("hello world", 7, "") => "hello w" */
        zvoca_str_t tc_null = zvoca_truncate("hello world", 11, 7, NULL, 0);
        CHECK(eq_str(tc_null, "hell..."));
        zvoca_str_free(tc_null);

        zvoca_str_t tc_empty = zvoca_truncate("hello world", 11, 7, "", 0);
        CHECK(eq_str(tc_empty, "hello w"));
        zvoca_str_free(tc_empty);

        /* pad("a", 3, NULL) => " a " vs pad("a", 3, "") => "a" */
        zvoca_str_t pd_null = zvoca_pad("a", 1, 3, NULL, 0);
        CHECK(eq_str(pd_null, " a "));
        zvoca_str_free(pd_null);

        zvoca_str_t pd_empty = zvoca_pad("a", 1, 3, "", 0);
        CHECK(eq_str(pd_empty, "a"));
        zvoca_str_free(pd_empty);
    }

    /* 4. Case */
    {
        zvoca_str_t s = zvoca_camel_case("bird-flight", 11);
        CHECK(eq_str(s, "birdFlight"));
        zvoca_str_free(s);

        zvoca_str_t ns[1] = { { "and", 3 } };
        zvoca_str_t t = zvoca_title_case("rock-and-roll", 13, ns, 1);
        CHECK(t.ptr != NULL && t.len > 0);
        zvoca_str_free(t);
    }

    /* 5. Chop & Index (signed int64_t + UTF-16 emoji) */
    {
        const char emoji[] = "\xF0\x9F\x98\x80"; /* U+1F600 */
        zvoca_str_t ch = zvoca_char_at(emoji, 4, 0);
        CHECK(ch.ptr != NULL && ch.len == 3 && memcmp(ch.ptr, "\xED\xA0\xBD", 3) == 0);
        zvoca_str_free(ch);

        uint32_t cp = 0;
        CHECK(zvoca_code_point_at(emoji, 4, 0, &cp) && cp == 0x1F600u);
        CHECK(!zvoca_code_point_at("hi", 2, -1, &cp));

        zvoca_str_t sl = zvoca_slice("florida", 7, -4, false, 0);
        CHECK(eq_str(sl, "rida"));
        zvoca_str_free(sl);

        CHECK(zvoca_index_of("morning", 7, "n", 1, false, 0) == 3);
        CHECK(zvoca_last_index_of("hello", 5, "h", 1, true, -1) == 0);
        CHECK(zvoca_last_index_of("hello", 5, "e", 1, true, -2) == -1);

        uint32_t err = ZVOCA_ERR_OK;
        CHECK(zvoca_search("Price: $100", 11, "\\d+", 3, &err) == 8 && err == ZVOCA_ERR_OK);
    }

    /* 6. Count (including callback + abort) */
    {
        CHECK(zvoca_count("hello", 5) == 5);
        CHECK(zvoca_count_substrings("banana", 6, "na", 2) == 2);

        pred_ctx_t ctx = { 0, false };
        bool aborted = false;
        size_t vowels = zvoca_count_where("hello world", 11, count_vowels_cb, &ctx, &aborted);
        CHECK(!aborted && vowels == 3 && ctx.calls == 11);

        pred_ctx_t abort_ctx = { 0, true };
        size_t res = zvoca_count_where("abxcd", 5, count_vowels_cb, &abort_ctx, &aborted);
        CHECK(aborted && res == 0 && abort_ctx.calls == 3);

        uint32_t err = ZVOCA_ERR_OK;
        CHECK(zvoca_count_words("hello world", 11, NULL, 0, &err) == 2 && err == ZVOCA_ERR_OK);
    }

    /* 7. Escape & Strip */
    {
        zvoca_str_t esc = zvoca_escape_html("<b>", 3);
        CHECK(eq_str(esc, "&lt;b&gt;"));
        zvoca_str_t unesc = zvoca_unescape_html(esc.ptr, esc.len);
        CHECK(eq_str(unesc, "<b>"));
        zvoca_str_free(esc);
        zvoca_str_free(unesc);

        zvoca_str_t stripped = zvoca_strip_tags("<b>hi</b>", 9, NULL, 0);
        CHECK(eq_str(stripped, "hi"));
        zvoca_str_free(stripped);
    }

    /* 8. Format (%c astral + NaN/Inf rejection) */
    {
        uint32_t err = ZVOCA_ERR_OK;
        zvoca_format_arg_t arg_cp = { ZVOCA_ARG_INTEGER, NULL, 0, 0x1F600, 0.0, false };
        zvoca_str_t em = zvoca_sprintf("%c", 2, &arg_cp, 1, &err);
        CHECK(err == ZVOCA_ERR_OK && eq_str(em, "\xF0\x9F\x98\x80"));
        zvoca_str_free(em);

        zvoca_format_arg_t arg_nan = { ZVOCA_ARG_FLOAT, NULL, 0, 0, (double)NAN, false };
        zvoca_str_t bad = zvoca_sprintf("%d", 2, &arg_nan, 1, &err);
        CHECK(bad.ptr == NULL && err == ZVOCA_ERR_OVERFLOW);

        zvoca_format_arg_t arg_inf = { ZVOCA_ARG_FLOAT, NULL, 0, 0, (double)INFINITY, false };
        zvoca_str_t bad2 = zvoca_sprintf("%u", 2, &arg_inf, 1, &err);
        CHECK(bad2.ptr == NULL && err == ZVOCA_ERR_OVERFLOW);
    }

    /* 9. Manipulate (repeat error, replaceAll UTF-8, wordWrap UTF-8) */
    {
        uint32_t err = ZVOCA_ERR_OK;
        zvoca_str_t neg = zvoca_repeat("a", 1, -1, &err);
        CHECK(neg.ptr == NULL && err == ZVOCA_ERR_INVALID_COUNT);

        zvoca_str_t rep = zvoca_repeat("ab", 2, 3, &err);
        CHECK(err == ZVOCA_ERR_OK && eq_str(rep, "ababab"));
        zvoca_str_free(rep);

        const char cafe[] = "caf\xC3\xA9";
        zvoca_str_t ra = zvoca_replace_all(cafe, 5, "", 0, "-", 1);
        CHECK(eq_str(ra, "-c-a-f-\xC3\xA9-"));
        zvoca_str_free(ra);

        const char double_cafe[] = "caf\xC3\xA9" "caf\xC3\xA9";
        zvoca_str_t ww = zvoca_word_wrap(double_cafe, 10, true, 4, NULL, 0, true, true);
        CHECK(eq_str(ww, "caf\n\xC3\xA9" "ca\nf\xC3\xA9"));
        zvoca_str_free(ww);
    }

    /* 10. Query & Split (including split_regex) */
    {
        CHECK(zvoca_is_alpha("hello", 5));
        CHECK(zvoca_starts_with("hello", 5, "he", 2, false, 0));
        CHECK(zvoca_ends_with("hello", 5, "lo", 2, false, 0));

        zvoca_str_list_t sr = zvoca_split_regex("a1b2c", 5, "\\d", 2, true, 2);
        CHECK(sr.items != NULL && sr.len == 2);
        CHECK(eq_str(sr.items[0], "a"));
        CHECK(eq_str(sr.items[1], "b"));
        zvoca_str_list_free(sr);

        zvoca_u32_list_t cps = zvoca_code_points("A\xF0\x9F\x98\x80", 5);
        CHECK(cps.items != NULL && cps.len == 2);
        CHECK(cps.items[0] == 'A' && cps.items[1] == 0x1F600u);
        zvoca_u32_list_free(cps);
    }

    printf("libzvoca C11 ABI test passed (v%s)!\n", zvoca_version());
    return 0;
}
