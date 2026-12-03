# Voice: koKR (Korean)

**A first attempt by a non-native speaker, to be redone.** Drafted 3 Dec
2026 with the addon's author: address, speech levels and how other players
are named were settled then; everything else here is a proposal. A willing
Korean contributor should go over this file and the words it produced, and
change whatever does not read like Korean written by a person. Their word
beats this file. Marked (?) = unchecked against the game client or a
native reader.

## Address and people
- **Prose and ledger lines** (Your Diary, the profile, timeline rows,
  tooltips, cards): **해라체**, the plain style Korean diaries are written
  in ("불모의 땅에서 브람을 처음 만났다."). The subject is **dropped**
  wherever Korean allows, which is nearly everywhere. Where it has to be
  said, **너**; never 당신, never 님 for the reader.
- **Ledger lines** take short noun endings (명사형 종결) where the English
  is a phrase, not a sentence: "브람과 처음 만남", "함께 퀘스트 1시간 5분".
- **Telling the player what to do** (Settings, confirm popups, hints, the
  intro parcel, key bindings' tips): **해요체** ("일기에 추가할까요?",
  "다시 불러오면 적용돼요."). Buttons and labels are bare nouns or verb
  stems ("추가", "삭제", "닫기").
- The diary never says 나 for itself.
- **Other players**: their **name**, or **상대** where the English says
  "they" about one person ("상대가 귓속말을 보냈다"). Ungendered; no
  그/그녀, no `<N:...>` forms. Several people: **그들** only where 상대
  would read as one person; better, the names or "모두".
- **`{you}` braces** hold 너 with its particle, since the particle turns on
  the name that replaces it in a shared diary: {너}, {너는}, {네가},
  {너를}, {너와}, {너랑}, {너의}/{네} (possessive), {너에게}, {너한테},
  {너도}, {너만}, and {너희}, {너희는}, {너희가} for "you two" (the name
  and 상대). Each is in `YOU_FOR` (`Grammar.lua`); a new braced word goes
  there first. A key that braces the reader must brace it in Korean too
  (the test checks), so in those keys 너 is said even where Korean would
  drop it: see "Not settled".

## Particles
Every particle after a value (a name, a zone, a creature, an item, a count)
is written as a mark, both forms, and `G.Agree` picks the one the word
before it takes: `%s<을/를>`, `%s<이/가>`, `%s<은/는>`, `%s<와/과>`,
`%s<으로/로>` ("서울로": ㄹ takes 로), `%s<이나/나>`, `%s<이랑/랑>`,
`%s<이다/다>`, `%s<이었다/였다>`, `%s<이라고/라고>` and the rest of
`PAIRS` in `Grammar.lua`. Either order works. The mark goes straight after
the placeholder, no space. Colour codes, a link's end and closing quotes
in between are looked through. A Latin name gets both ("Thrall이(가)"),
as Korean text writes it. Particles after the words' own Korean (not a
value) are written out plain.

## Tense
- Prose: past (했다) for what happened, present (한다/이다) for what
  stands. Hindsight ("would meet again"): **-게 된다/-게 되었다**
  ("15레벨에 다시 만나게 되었다").
- Ledger: noun endings or a bare past; no 했습니다 anywhere.
- A spoken time arrives whole ("30분", "반 시간"): templates take it as a
  span ("%s 동안", "%s 뒤", "%s 함께").

## Typography
- Quotes **'…'** inside a sentence for a title or a note, **"…"** for
  speech (?); the characters come from `L["“##quote open"]` /
  `L["”##quote close"]`. Ellipsis **…** (one character).
- **No middle dots, ever** (`tests/copy_rules.lua`), and no 가운뎃점 (·)
  between list items either: a comma.
- Dates: "11월 14일", with the year "2026년 11월 14일", weekday
  "11월 14일 토요일". `G.Day` is the figure; the date's words carry 일.
- Time of day "18:30"; in prose "오후 6시 30분" (?). Durations "1시간
  5분", "30분".
- **Figures** for every count (3번, 5회, 12레벨), as the client writes
  them; native number words (한 번, 두 번) only in set phrases. Ordinals
  "N번째" (`G.Ordinal`), "첫" before a noun for the first ("첫 만남").
- One plural form (`G.PluralForm`): every form shows the count. Never
  add 들 to a counted noun.
- Spaces (띄어쓰기) as standard Korean; a unit sits on its figure ("3번",
  "12레벨"). No space between a value and its particle mark.
- Lists: "A, B와 C" (`%1$s<와/과> %2$s`), never "및" for names.

## Game terms (the koKR client's words, all (?) until checked against its string tables, as zhTW was: wago.tools, the build's GlobalStrings)
| English | koKR |
|---|---|
| level | 레벨 ("12레벨") |
| group / party | 파티 |
| raid | 공격대 |
| dungeon | 던전 |
| boss | 우두머리 |
| rare (creature) / elite | 희귀 / 정예 |
| quest | 퀘스트 |
| duel | 결투 |
| guild | 길드 |
| battleground | 전장 |
| World PvP | 월드 PvP |
| zone | 지역 |
| flight | 비행 |
| profession | 전문 기술 |
| pet / tame | 야수 / 길들이기 |
| campfire | 모닥불 |
| whisper | 귓속말 |
| trade | 거래 |
| resurrection | 부활 |
| Horde / Alliance | 호드 / 얼라이언스 |
| Need / Greed | 입찰 / 차비 |
| item quality green / blue / purple | 고급 / 희귀 / 영웅 (cards say the colour: 녹색, 파란색, 보라색) |
| gold / silver / copper | 골드 / 실버 / 코퍼 |

## The diary's own words (one each, kept) (?)
| English | koKR |
|---|---|
| the diary | 일기 (the addon's name stays **Social Diary**) |
| Your Diary (the page) | 나의 일기 |
| add to the diary | 일기에 적다 / 일기에 추가 (button) |
| pencilled in | 연필로 적어 둔 |
| inked | 잉크로 적은 |
| rub out / remove | 지우다 |
| delete for good | 삭제 |
| the road / route | 길 |
| sighting | 목격 |
| reunion | 재회 |
| witness | 목격자 |
| close call | 위기일발 |
| hunt | 사냥 |
| first met | 처음 만남 |
| foe | 적 |
| card / page / slip | 카드 / 페이지 / 쪽지 |
| People | 사람들 |

## Settled in the first run (3 Dec 2026, by the lead, for the areas to agree)
| English | koKR |
|---|---|
| number words "one" … "fifty-five" | figures ("1" … "55"): counts read "%s개", "%s번" |
| "twice" | "" (2 takes "%d번") |
| first … twelfth (##match, ##death, ##time) | 첫 번째 … 열두 번째; past them `G.Ordinal` "13번째" |
| open world | 필드 |
| stranger | 낯선 사람 |
| note (on a person, a map) | 메모 |
| the journal (the book window) / the diary | 일기장 / 일기 |
| Remember this | 기억해 두기 |
| toast | 알림 |
| battleground match; same side / other side | 경기; 같은 편 / 상대편 |
| Recording (Settings section) / Recently nearby | 기록 / 최근에 스친 사람 |
| Feedback | 피드백 |
| preset tags | 친구 / 도우미 / 적 / 기피 |
| Done | 완료 |
| plate / sheet / board / roll | 도판 / 기록지 / 점수판 / 명단 |
| chat output (`/sd`, ns.Print) | 해요체, help lines as noun phrases |

Grammar changes the run asked for: the reader's 너/나 before `<이/가>`
become 네가/내가 (`Agree`); `EACH_PLACE = true`, since the timeline's
two-place headline gives only the first name its place word ("멀고어에서와
듀로타에서"); "through" is "%s 경유", which can stand twice in one line.

## Length
Korean runs about as long as the English in characters but each glyph is
wider; expect lines 10 to 30 % wider. Tight: toast cards, the reunion
toast, the key-binding column, tickets, Settings labels and their one-line
hints, tab names, map legends. Prefer the noun ending there ("재회함" over
"다시 만나게 되었다").

## Grammar.lua
`PluralForm` one form; `Upper`/`Capital` the English (ASCII only, so a
Latin name keeps its capitals); `Ordinal` "N번째"; `Day` the figure;
`Genitive` adds 의 (so `"%s's story"` is `"%s 이야기"`); `KillerName`,
`Plural`, `ItemWord`, `PeopleSortLabel` unchanged; `NO_ARTICLE`;
`FirstsHeading` "첫 가방과 녹색 아이템!"; `PLACE` the name then its
particle ("%s에서", "%s<으로/로>", "%s<을/를> 지나"); `ZONES`, `DUNGEONS`,
`SUBZONES` empty (place names come from the client).

## Not settled
- **The reader the code braces is always said.** Korean drops "you", but a
  key with `{you}` must keep a braced word, and for the reader's own
  character the brace only loses its braces: "{네가} 죽었다" reads "네가
  죽었다", where Korean would write "죽었다". A framework fault (a braced
  word that is empty for the reader and the name for another character
  would fix it); until it lands, those keys say 너.
- Whether "나의 일기" or "내 일기" for the page.
- Every (?) above: game terms against the client's string tables; the
  diary's words by a native reader.
- Framework faults found in the first run (code, never worked round in the
  words): `Arrived %s##zone` gets "X에서" where 도착 wants 에; `%s for the
  first time##zone` takes the "into" role ("멀고어 안으로"); `%s and
  around` gets a finished place phrase; CityTrips' item phrase puts the
  count before the name in code ("2 리넨 천"); values filled by ns.Print's
  plain `:format` or a StaticPopup never pass `Agree`, so those keys write
  "을(를)".
- Counters a native should check: 우두머리 %d마리 (bosses), 마리 for kills.
- No in-client round yet: fonts, widths, particles on real names.
