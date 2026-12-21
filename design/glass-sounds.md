# Glass Points sounds

`ios/BeeKingdom/Sounds/glass-burst.wav` and `glass-tinkle-1.wav` to `glass-tinkle-6.wav` are cut
from real recordings of glass breaking by **Gravity Sound**, licensed **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/),
from Wikimedia Commons:

1. https://commons.wikimedia.org/wiki/File:Glass_breaking_(Gravity_Sound).wav
2. https://commons.wikimedia.org/wiki/File:Glass_breaking_2_(Gravity_Sound).wav
3. https://commons.wikimedia.org/wiki/File:Glass_breaking_3_(Gravity_Sound).wav
4. https://commons.wikimedia.org/wiki/File:Glass_breaking_4_(Gravity_Sound).wav

Changes (ffmpeg; the downloads are not kept in the repo):

- `glass-burst.wav`: the hits of recordings 1, 2 (from 0.08 s) and 4 layered 0, 30 and 65 ms apart,
  mono, 0.6 s, faded out from 0.45 s, limited to -1 dB. Plays once as the losers' glass breaks.
- `glass-tinkle-1..6.wav`: pieces of the recordings' tails, where fragments are still falling
  (3: 0.15–0.42 s, 3: 0.42–0.76 s, 1: 0.18–0.5 s, 2: 0.28–0.5 s, 4: 0.18–0.4 s, 3: 0.28–0.55 s),
  high-passed at 1800 Hz, faded in and out, loudness-normalised to -24 LUFS. Played quietly and
  at random as the shards fall.

CC BY needs credit where players can see it: the New game screen in Glass Points says
"Glass sounds by Gravity Sound, CC BY 4.0".
