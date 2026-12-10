// Minimal read-only TAR index (plain C, no dependencies).
// Handles ustar, GNU long names ('L') and pax headers ('x'). Uncompressed tar only.
#ifndef TarIndex_h
#define TarIndex_h

#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>

typedef void (*TarEntryFn)(void *ctx, const char *name, uint64_t dataOff, uint64_t size);

static uint64_t tar_num(const uint8_t *p, int len) {
	if (p[0] & 0x80) { // GNU base-256 encoding for very large values
		uint64_t v = p[0] & 0x7f;
		for (int i = 1; i < len; i++) v = (v << 8) | p[i];
		return v;
	}
	uint64_t v = 0;
	int i = 0;
	while (i < len && (p[i] == ' ' || p[i] == 0)) i++;
	for (; i < len && p[i] >= '0' && p[i] <= '7'; i++) v = (v << 3) | (uint64_t)(p[i] - '0');
	return v;
}

// A real tar header has a matching checksum. An all-zero block (end of archive) does not.
static int tar_header_valid(const uint8_t *h) {
	uint64_t stored = tar_num(h + 148, 8);
	uint64_t sum = 0;
	for (int i = 0; i < 512; i++) sum += (i >= 148 && i < 156) ? 32 : h[i];
	return sum == stored;
}

// Reads "<len> key=value\n" records. Fills path / size if present.
static void tar_pax(const uint8_t *d, uint64_t n, char *path, size_t pathCap, int *hasPath, uint64_t *size, int *hasSize) {
	uint64_t p = 0;
	while (p < n) {
		uint64_t len = 0, q = p;
		while (q < n && d[q] >= '0' && d[q] <= '9') len = len * 10 + (d[q++] - '0');
		if (q >= n || d[q] != ' ' || len == 0 || len > n - p) break;
		const uint8_t *rec = d + q + 1;
		uint64_t recLen = len - (q + 1 - p);
		if (recLen > 0 && rec[recLen - 1] == '\n') recLen--;
		if (recLen > 5 && memcmp(rec, "path=", 5) == 0) {
			uint64_t l = recLen - 5;
			if (l >= pathCap) l = pathCap - 1;
			memcpy(path, rec + 5, l);
			path[l] = 0;
			*hasPath = 1;
		} else if (recLen > 5 && memcmp(rec, "size=", 5) == 0) {
			uint64_t v = 0;
			for (uint64_t i = 5; i < recLen && rec[i] >= '0' && rec[i] <= '9'; i++) v = v * 10 + (rec[i] - '0');
			*size = v;
			*hasSize = 1;
		}
		p += len;
	}
}

// Calls fn for every regular file. Returns how many were found.
static int tar_parse(const uint8_t *b, uint64_t n, TarEntryFn fn, void *ctx) {
	enum { CAP = 4096 };
	char longName[CAP], paxPath[CAP], name[CAP];
	int hasLong = 0, hasPax = 0, hasPaxSize = 0, count = 0;
	uint64_t paxSize = 0, off = 0;

	while (off + 512 <= n) {
		const uint8_t *h = b + off;
		if (!tar_header_valid(h)) break;
		char type = (char)h[156];
		uint64_t size = tar_num(h + 124, 12);
		uint64_t data = off + 512;
		int meta = (type == 'L' || type == 'x' || type == 'g' || type == 'K');
		if (!meta && hasPaxSize) size = paxSize;
		if (size > n - data) break; // truncated or corrupt
		uint64_t next = data + ((size + 511) & ~(uint64_t)511);

		if (type == 'L') {
			uint64_t l = size < CAP - 1 ? size : CAP - 1;
			memcpy(longName, b + data, l);
			longName[l] = 0;
			longName[strnlen(longName, CAP)] = 0;
			hasLong = 1;
		} else if (type == 'x') {
			tar_pax(b + data, size, paxPath, CAP, &hasPax, &paxSize, &hasPaxSize);
		} else if (type == 'g' || type == 'K') {
			// ignored
		} else {
			if (type == '0' || type == 0 || type == '7') {
				if (hasPax) {
					strncpy(name, paxPath, CAP - 1); name[CAP - 1] = 0;
				} else if (hasLong) {
					strncpy(name, longName, CAP - 1); name[CAP - 1] = 0;
				} else {
					char base[101];
					memcpy(base, h, 100); base[100] = 0;
					if (memcmp(h + 257, "ustar", 5) == 0 && h[345]) {
						char prefix[156];
						memcpy(prefix, h + 345, 155); prefix[155] = 0;
						snprintf(name, CAP, "%s/%s", prefix, base);
					} else {
						strncpy(name, base, CAP - 1); name[CAP - 1] = 0;
					}
				}
				fn(ctx, name, data, size);
				count++;
			}
			hasLong = hasPax = hasPaxSize = 0;
		}
		off = next;
	}
	return count;
}

#endif
