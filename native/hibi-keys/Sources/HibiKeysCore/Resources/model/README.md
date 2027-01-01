かな漢字変換の候補を並べ直す言語モデルの置き場。`python3 scripts/make-kana-lm.py` が kana.hlm を作る（約10MB。リポジトリには入れない）。
なくても動く（前の文を見ない、これまでの変換になる）。
もとのモデル：mitsume-v1-nano（Apache License 2.0, sizumita）https://huggingface.co/sizumita/mitsume-v1-nano 。言語モデルの部分だけを8ビットに変えたもの。
