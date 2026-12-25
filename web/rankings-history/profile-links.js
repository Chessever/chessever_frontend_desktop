// The players in the published rankings tables. Paths verified against the
// player and Memorial registries. Archive IDs can be missing or reassigned.
const featured = new Map([
  ["Robert J Fischer", { id: 2000016, born: 1943, path: "/player/robert-james-fischer/2000016" }],
  ["Anatoly Karpov", { id: 4100026, born: 1951, path: "/player/anatoly-karpov/4100026/about" }],
  ["Garry Kasparov", { id: 4100018, born: 1963, path: "/player/garry-kasparov/4100018/about" }],
  ["Vladimir Kramnik", { id: 4101588, born: 1975, path: "/player/vladimir-kramnik/4101588/about" }],
  ["Veselin Topalov", { id: 2900084, born: 1975, path: "/player/veselin-topalov/2900084/about" }],
  ["Viswanathan Anand", { id: 5000017, born: 1969, path: "/player/viswanathan-anand/5000017/about" }],
  ["Magnus Carlsen", { id: 1503014, born: 1990, path: "/player/magnus-carlsen/1503014/about" }],
  ["Nona Gaprindashvili", { id: 13600125, born: 1941, path: "/player/nona-gaprindashvili/13600125/about" }],
  ["Maia Chiburdanidze", { id: 13600036, born: 1961, path: "/player/maia-chiburdanidze/13600036/about" }],
  ["Nana Alexandria", { id: 13600230, born: 1949, path: "/player/nana-alexandria/13600230/about" }],
  ["Pia Cramling", { id: 1700030, born: 1963, path: "/player/pia-cramling/1700030/about" }],
  ["Susan Polgar", { id: 700088, born: 1969, path: "/player/susan-polgar/700088/about" }],
  ["Judit Polgar", { id: 700070, born: 1976, path: "/player/judit-polgar/700070/about" }],
  ["Hou Yifan", { id: 8602980, born: 1994, path: "/player/yifan-hou/8602980/about" }],
  ["Boris V. Spassky", { id: 600024, born: 1937, path: "/player/boris-v-spassky/600024" }],
  ["Tigran Petrosian", { id: null, born: 1929, path: "/player/tigran-petrosian/memorial-4e20c8c79b0f49a7" }],
  ["Lev Polugaevsky", { id: null, born: 1934, path: "/player/lev-polugaevsky/memorial-c59bf0f075b125a9" }],
  ["Viktor Korchnoi", { id: 1300016, born: 1931, path: "/player/viktor-korchnoi/1300016" }],
  ["Lajos Portisch", { id: 700037, born: 1937, path: "/player/lajos-portisch/700037/about" }],
  ["Mikhail Botvinnik", { id: null, born: 1911, path: "/player/mikhail-botvinnik/memorial-cb8593a7833f74ce" }],
  ["Bent Larsen", { id: 1400029, born: 1935, path: "/player/bent-larsen/memorial-cdb360aa0e22682b" }],
  ["Mikhail N. Tal", { id: null, born: 1936, path: "/player/mikhail-tal/memorial-e03cdf6af47b368c" }],
  ["Fabiano Caruana", { id: 2020009, born: 1992, path: "/player/fabiano-caruana/2020009/about" }],
  ["Hikaru Nakamura", { id: 2016192, born: 1987, path: "/player/hikaru-nakamura/2016192/about" }],
  ["Javokhir Sindarov", { id: 14205483, born: 2005, path: "/player/javokhir-sindarov/14205483/about" }],
  ["Wei Yi", { id: 8603405, born: 1999, path: "/player/yi-wei/8603405/about" }],
  ["Wesley So", { id: 5202213, born: 1993, path: "/player/wesley-so/5202213/about" }],
  ["Alireza Firouzja", { id: 12573981, born: 2003, path: "/player/alireza-firouzja/12573981/about" }],
  ["Anish Giri", { id: 24116068, born: 1994, path: "/player/anish-giri/24116068/about" }],
  ["Nodirbek Abdusattorov", { id: 14204118, born: 2004, path: "/player/nodirbek-abdusattorov/14204118/about" }],
  ["Praggnanandhaa R", { id: 25059530, born: 2005, path: "/player/praggnanandhaa-r/25059530/about" }],
]);

export function historyProfile(name, player) {
  const entry = featured.get(name);
  if (!entry || (player && (entry.id !== player[4] || entry.born !== player[2]))) return null;
  return entry.path;
}
