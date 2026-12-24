#include "native_seal.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <godot_cpp/core/class_db.hpp>

namespace blackday {
namespace {

using Digest = std::array<uint8_t, 32>;
constexpr size_t BLOCK = 64;

// FIPS 180-4.
class Sha256 {
	std::array<uint32_t, 8> h{ 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f,
		0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
	std::array<uint8_t, BLOCK> tail{};
	uint64_t size = 0;

	static constexpr std::array<uint32_t, 64> K{
		0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
		0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
		0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
		0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
		0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
		0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
		0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
		0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
	};

	static uint32_t turn(uint32_t v, int by) { return (v >> by) | (v << (32 - by)); }

	void block(const uint8_t *p) {
		std::array<uint32_t, 64> w{};
		for (size_t i = 0; i < 16; ++i) {
			w[i] = uint32_t(p[i * 4]) << 24 | uint32_t(p[i * 4 + 1]) << 16 |
					uint32_t(p[i * 4 + 2]) << 8 | uint32_t(p[i * 4 + 3]);
		}
		for (size_t i = 16; i < 64; ++i) {
			const uint32_t a = turn(w[i - 15], 7) ^ turn(w[i - 15], 18) ^ (w[i - 15] >> 3);
			const uint32_t b = turn(w[i - 2], 17) ^ turn(w[i - 2], 19) ^ (w[i - 2] >> 10);
			w[i] = w[i - 16] + a + w[i - 7] + b;
		}
		auto v = h;
		for (size_t i = 0; i < 64; ++i) {
			const uint32_t s1 = turn(v[4], 6) ^ turn(v[4], 11) ^ turn(v[4], 25);
			const uint32_t t1 = v[7] + s1 + ((v[4] & v[5]) ^ (~v[4] & v[6])) + K[i] + w[i];
			const uint32_t s0 = turn(v[0], 2) ^ turn(v[0], 13) ^ turn(v[0], 22);
			const uint32_t t2 = s0 + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
			for (size_t j = 7; j > 0; --j) v[j] = v[j - 1];
			v[4] += t1;
			v[0] = t1 + t2;
		}
		for (size_t i = 0; i < 8; ++i) h[i] += v[i];
	}

public:
	void add(const uint8_t *data, size_t count) {
		for (size_t i = 0; i < count; ++i) {
			tail[size++ % BLOCK] = data[i];
			if (size % BLOCK == 0) block(tail.data());
		}
	}

	Digest finish() {
		const uint64_t bits = size * 8;
		const uint8_t one = 0x80, zero = 0;
		add(&one, 1);
		while (size % BLOCK != BLOCK - 8) add(&zero, 1);
		for (int i = 7; i >= 0; --i) {
			const auto byte = uint8_t(bits >> (i * 8));
			add(&byte, 1);
		}
		Digest out{};
		for (size_t i = 0; i < out.size(); ++i) out[i] = uint8_t(h[i / 4] >> (24 - i % 4 * 8));
		return out;
	}
};

Digest hmac_of(const uint8_t *key, size_t length, const uint8_t *data, size_t count) {
	std::array<uint8_t, BLOCK> pad{};
	if (length > BLOCK) {
		Sha256 shorter;
		shorter.add(key, length);
		const auto digest = shorter.finish();
		std::memcpy(pad.data(), digest.data(), digest.size());
	} else if (length) {
		std::memcpy(pad.data(), key, length);
	}
	for (auto &b : pad) b ^= 0x36;
	Sha256 inner;
	inner.add(pad.data(), pad.size());
	inner.add(data, count);
	const auto middle = inner.finish();
	for (auto &b : pad) b ^= 0x36 ^ 0x5c;
	Sha256 outer;
	outer.add(pad.data(), pad.size());
	outer.add(middle.data(), middle.size());
	return outer.finish();
}

godot::String hex(const Digest &digest) {
	const char *digits = "0123456789abcdef";
	char text[65]{};
	for (size_t i = 0; i < digest.size(); ++i) {
		text[i * 2] = digits[digest[i] >> 4];
		text[i * 2 + 1] = digits[digest[i] & 15];
	}
	return godot::String(text);
}

// The key is the XOR of these: it never lies in the file. Changing it makes every signed file
// of the player unreadable. Volatile: otherwise the compiler folds the two into the key.
const volatile uint8_t MASK_A[48] = {
	0x92, 0x65, 0x7f, 0xe5, 0xcb, 0x3b, 0xba, 0x51, 0xf2, 0x89, 0x77, 0x16,
	0x6e, 0xba, 0x23, 0x84, 0x1f, 0xb7, 0xc2, 0x02, 0x23, 0x36, 0xe3, 0xac,
	0xf8, 0xf2, 0x64, 0x6d, 0x74, 0x73, 0x38, 0x24, 0xce, 0xeb, 0x45, 0xb9,
	0xc9, 0xb8, 0x7f, 0xc3, 0xe9, 0x94, 0xc3, 0xc0, 0x51, 0x1a, 0x9f, 0xee
};
const volatile uint8_t MASK_B[48] = {
	0xbb, 0xdb, 0x8f, 0x02, 0x7e, 0xff, 0x97, 0x5a, 0xeb, 0x50, 0x1a, 0x2b,
	0x54, 0x3e, 0x73, 0x12, 0x66, 0x6a, 0x56, 0x5e, 0xa6, 0xc1, 0x90, 0x9f,
	0x16, 0xd4, 0xc2, 0x42, 0x5b, 0x57, 0x70, 0x34, 0x9f, 0x7f, 0x6b, 0x64,
	0x5b, 0xe2, 0x63, 0x05, 0xe1, 0x35, 0x35, 0x10, 0xb6, 0x33, 0x03, 0x09
};

} // namespace

void NativeSeal::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("signature", "payload"), &NativeSeal::signature);
	godot::ClassDB::bind_static_method("NativeSeal", godot::D_METHOD("hmac", "key", "payload"),
			&NativeSeal::hmac);
}

godot::String NativeSeal::signature(const godot::PackedByteArray &payload) const {
	uint8_t key[sizeof(MASK_A)];
	for (size_t i = 0; i < sizeof(key); ++i) key[i] = uint8_t(MASK_A[i] ^ MASK_B[i]);
	const auto digest = hmac_of(key, sizeof(key), payload.ptr(), size_t(payload.size()));
	volatile uint8_t *wipe = key;
	for (size_t i = 0; i < sizeof(key); ++i) wipe[i] = 0;
	return hex(digest);
}

godot::String NativeSeal::hmac(const godot::PackedByteArray &key, const godot::PackedByteArray &payload) {
	return hex(hmac_of(key.ptr(), size_t(key.size()), payload.ptr(), size_t(payload.size())));
}

} // namespace blackday
