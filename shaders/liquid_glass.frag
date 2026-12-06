#version 460 core
// Liquid Glass: преломление фона у кромки (линза), хроматическая аберрация,
// лёгкое размытие и подсветка. Работает как фильтр фона (Impeller: iOS/Android).
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;       // размер текстуры фона (px) — обязан быть первым
uniform vec2 uView;       // размер экрана в логических px
uniform vec4 uRect;       // l, t, r, b формы, логические px
uniform float uRadius;    // радиус скругления
uniform float uBezel;     // ширина преломляющей кромки
uniform float uRefract;   // сила смещения
uniform float uBlur;      // радиус размытия
uniform float uDisp;      // хроматическая аберрация 0..1
uniform vec4 uTint;       // цвет подкраски (rgb) + сила (a)
uniform float uBright;    // поднять яркость (светлая тема) / притемнить (<0)
uniform sampler2D uTexture;

out vec4 fragColor;

float sdRound(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// px — логические координаты экрана
vec3 tap(vec2 px) {
  return texture(uTexture, clamp(px / uView, vec2(0.0), vec2(1.0))).rgb;
}

// Размытие: 12 отсчётов по двум кольцам + центр.
vec3 blurAt(vec2 px) {
  if (uBlur < 0.5) return tap(px);
  vec3 acc = tap(px) * 2.0;
  float w = 2.0;
  for (int i = 0; i < 6; i++) {
    float a = float(i) * 1.0472;
    vec2 d = vec2(cos(a), sin(a));
    acc += tap(px + d * uBlur * 0.5) * 1.5;
    acc += tap(px + vec2(d.y, -d.x) * uBlur) * 1.0;
    w += 2.5;
  }
  return acc / w;
}

void main() {
  vec2 frag = FlutterFragCoord().xy * uView / uSize; // в логические px
  vec2 c = (uRect.xy + uRect.zw) * 0.5;
  vec2 hb = max((uRect.zw - uRect.xy) * 0.5, vec2(1.0));
  float r = min(uRadius, min(hb.x, hb.y));
  vec2 p = frag - c;
  float d = sdRound(p, hb, r); // < 0 внутри

  // Нормаль к кромке
  const float e = 1.0;
  vec2 n = vec2(sdRound(p + vec2(e, 0.0), hb, r) - sdRound(p - vec2(e, 0.0), hb, r),
                sdRound(p + vec2(0.0, e), hb, r) - sdRound(p - vec2(0.0, e), hb, r));
  n = n / max(length(n), 1e-4);

  // Профиль «линзы»: у самой кромки смещение максимальное, к центру плавно 0.
  float t = clamp(-d / max(uBezel, 1.0), 0.0, 1.0);
  float bend = 1.0 - sqrt(1.0 - (1.0 - t) * (1.0 - t)); // четверть окружности
  vec2 off = -n * bend * uRefract;

  vec3 col;
  if (uDisp > 0.001) {
    vec2 ca = off * uDisp * 0.35;
    col = vec3(blurAt(frag + off - ca).r, blurAt(frag + off).g, blurAt(frag + off + ca).b);
  } else {
    col = blurAt(frag + off);
  }

  // Чуть больше насыщенности, как у настоящего стекла
  float l = dot(col, vec3(0.299, 0.587, 0.114));
  col = mix(vec3(l), col, 1.18);
  col = uBright >= 0.0 ? mix(col, vec3(1.0), uBright) : col * (1.0 + uBright);
  col = mix(col, uTint.rgb, uTint.a);

  // Френель: светлая тонкая кромка, ярче сверху-слева и снизу-справа
  float rim = smoothstep(1.2, 0.0, -d);
  float ang = abs(dot(n, normalize(vec2(-0.7, -1.0))));
  col += rim * (0.10 + 0.55 * pow(ang, 3.0));
  // Мягкое внутреннее свечение вдоль кромки
  col += (1.0 - t) * (1.0 - t) * 0.06;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
