// The usage history: one row per provider, reading and day (schema version 2). Each call opens the
// file and closes it again.
#include <sqlite3.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static const char *TABLE =
    "CREATE TABLE IF NOT EXISTS readings (day_start REAL NOT NULL, provider TEXT NOT NULL, reading TEXT NOT NULL,"
    " is_chart INTEGER NOT NULL DEFAULT 0, tokens INTEGER, used_percent INTEGER, amount REAL, unit TEXT, reset_at REAL,"
    " observed_at REAL NOT NULL, PRIMARY KEY (day_start, provider, reading));"
    "CREATE INDEX IF NOT EXISTS readings_day_index ON readings(day_start);"
    "PRAGMA user_version = 2;";

// ?1 provider, ?2 reading, ?3 charted, ?4 tokens, ?5 used, ?6 reset, ?7 observed, ?8 date or null.
static const char *SAVE =
    "INSERT INTO readings (day_start, provider, reading, is_chart, tokens, used_percent, reset_at, observed_at)"
    " VALUES (CAST(CASE WHEN ?8 IS NULL THEN strftime('%s', ?7, 'unixepoch', 'localtime', 'start of day', 'utc')"
    " ELSE strftime('%s', ?8, 'utc') END AS REAL), ?1, ?2, ?3, ?4, ?5, ?6, ?7)"
    " ON CONFLICT(day_start, provider, reading) DO UPDATE SET"
    " is_chart = MAX(readings.is_chart, excluded.is_chart),"
    " tokens = CASE WHEN excluded.tokens IS NULL THEN readings.tokens WHEN readings.tokens IS NULL THEN excluded.tokens"
    "  ELSE MAX(readings.tokens, excluded.tokens) END,"
    " used_percent = CASE WHEN excluded.used_percent IS NULL THEN readings.used_percent"
    "  WHEN excluded.observed_at >= readings.observed_at THEN excluded.used_percent ELSE readings.used_percent END,"
    " reset_at = CASE WHEN excluded.reset_at IS NULL THEN readings.reset_at"
    "  WHEN excluded.observed_at >= readings.observed_at THEN excluded.reset_at ELSE readings.reset_at END,"
    " observed_at = MAX(readings.observed_at, excluded.observed_at);";

static char *text(const uint8_t *bytes, size_t length) {
    char *out = malloc(length + 1);
    if (!out) return NULL;
    memcpy(out, bytes, length);
    out[length] = 0;
    return out;
}

static int number(sqlite3 *db, const char *sql) {
    sqlite3_stmt *q = NULL;
    int n = -1;
    if (sqlite3_prepare_v2(db, sql, -1, &q, NULL) == SQLITE_OK && sqlite3_step(q) == SQLITE_ROW) n = sqlite3_column_int(q, 0);
    sqlite3_finalize(q);
    return n;
}

static int save(sqlite3_stmt *q, char *line) {
    char *part[8];
    int n = 0;
    for (char *p; n < 8 && (p = strsep(&line, "\t"));) part[n++] = p;
    int reading = n == 7 && !strcmp(part[0], "R"), tokens = n == 6 && !strcmp(part[0], "T");
    if (!reading && !tokens) return 0;
    sqlite3_reset(q);
    sqlite3_clear_bindings(q);
    sqlite3_bind_text(q, 1, part[1], -1, SQLITE_TRANSIENT);
    sqlite3_bind_text(q, 2, part[2], -1, SQLITE_TRANSIENT);
    if (reading) {
        sqlite3_bind_int(q, 3, atoi(part[3]));
        sqlite3_bind_int(q, 5, atoi(part[4]));
        if (atoll(part[5])) sqlite3_bind_int64(q, 6, atoll(part[5]));
        sqlite3_bind_int64(q, 7, atoll(part[6]));
    } else {
        sqlite3_bind_int(q, 3, 1);
        sqlite3_bind_int64(q, 4, atoll(part[4]));
        sqlite3_bind_int64(q, 7, atoll(part[5]));
        sqlite3_bind_text(q, 8, part[3], -1, SQLITE_TRANSIENT);
    }
    return sqlite3_step(q) == SQLITE_DONE;
}

uint64_t dw_record(const uint8_t *path, size_t pathLength, const uint8_t *lines, size_t length) {
    char *file = text(path, pathLength), *all = text(lines, length), *rest = all;
    sqlite3 *db = NULL;
    sqlite3_stmt *q = NULL;
    int ok = file && all && sqlite3_open_v2(file, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL) == SQLITE_OK;
    if (ok) {
        sqlite3_busy_timeout(db, 2000);
        int version = number(db, "PRAGMA user_version");
        // An empty file gets the table. Any other version is left alone, whoever wrote it.
        if (version == 0 && number(db, "SELECT COUNT(*) FROM sqlite_master") == 0)
            ok = sqlite3_exec(db, "PRAGMA journal_mode = WAL;", NULL, NULL, NULL) == SQLITE_OK && sqlite3_exec(db, TABLE, NULL, NULL, NULL) == SQLITE_OK;
        else ok = version == 2;
    }
    if (ok && (ok = sqlite3_exec(db, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK)) {
        ok = sqlite3_prepare_v2(db, SAVE, -1, &q, NULL) == SQLITE_OK;
        for (char *line; ok && (line = strsep(&rest, "\n"));) if (*line) ok = save(q, line);
        sqlite3_finalize(q);
        // 400 days are kept, as before.
        ok = ok && sqlite3_exec(db, "DELETE FROM readings WHERE day_start < strftime('%s', 'now', '-401 days')", NULL, NULL, NULL) == SQLITE_OK;
        if (sqlite3_exec(db, ok ? "COMMIT" : "ROLLBACK", NULL, NULL, NULL) != SQLITE_OK) ok = 0;
    }
    sqlite3_close(db);
    free(file);
    free(all);
    return ok;
}

uint64_t dw_history(const uint8_t *path, size_t pathLength, uint64_t days, uint8_t *out, size_t room) {
    char *file = text(path, pathLength);
    sqlite3 *db = NULL;
    sqlite3_stmt *q = NULL;
    uint64_t length = 0;
    int state = SQLITE_ERROR;
    if (file && sqlite3_open_v2(file, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 500);
        state = sqlite3_prepare_v2(db,
            "SELECT provider || char(9) || ago || char(9) || ifnull(used_percent, '') || char(9) || ifnull(tokens, '') || char(10) FROM"
            " (SELECT *, CAST(round(julianday('now', 'localtime', 'start of day') - julianday(day_start, 'unixepoch', 'localtime', 'start of day')) AS INTEGER) AS ago"
            " FROM readings WHERE is_chart = 1) WHERE ago >= 0 AND ago < ?1 ORDER BY ago DESC", -1, &q, NULL);
        if (state == SQLITE_OK) sqlite3_bind_int64(q, 1, (int64_t)days);
        while (state == SQLITE_OK && (state = sqlite3_step(q)) == SQLITE_ROW) {
            size_t n = (size_t)sqlite3_column_bytes(q, 0);
            const void *row = sqlite3_column_text(q, 0);
            if (length + n > room) break;
            memcpy(out + length, row, n);
            length += n;
            state = SQLITE_OK;
        }
        sqlite3_finalize(q);
    }
    sqlite3_close(db);
    free(file);
    return state == SQLITE_DONE ? length : UINT64_MAX;
}
