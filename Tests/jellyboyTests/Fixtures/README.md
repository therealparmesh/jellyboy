# Audio-track fixture

`audio-tracks.mp4` is one second of generated black video and silent AAC audio: two English tracks and one French track. It exercises real AVFoundation media-selection groups without network access or copyrighted media.

Regenerate with FFmpeg from the repository root:

```sh
ffmpeg -y -v error -f lavfi -i color=c=black:s=160x90:d=1 \
  -f lavfi -i anullsrc=r=8000:cl=mono \
  -map 0:v -map 1:a -map 1:a -map 1:a -c:v libx264 -c:a aac -t 1 \
  -metadata:s:a:0 language=eng -metadata:s:a:1 language=eng -metadata:s:a:2 language=fra \
  -disposition:a:0 default -disposition:a:1 0 -disposition:a:2 0 \
  Tests/jellyboyTests/Fixtures/audio-tracks.mp4
```
