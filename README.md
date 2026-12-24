# 注音輸入法自動打字試跑

這個分支只用來確認一件事：GitHub 的 macOS 機器能不能自動安裝注音輸入法、切換過去，再由程式逐鍵打字並讀回結果。

- 這不是評測。10 句都是另外寫的假題，結果不算成績，也不比較輸入法。
- `trial.sh` 只在 GitHub Actions 上執行，因為它會安裝輸入法並占用鍵盤焦點。
- `driver/`、`tools/tisctl.swift` 改自 KoukeNeko/Project-Key 的 `tools/fair-eval/mac/`，commit `fedaa5ce`，MIT 授權，見 `LICENSE-Project-Key.txt`。
- 輸入法由各自的官方 Release 下載，並核對 SHA-256。這個分支不含安裝檔。
- 小麥注音和 macOS 內建注音沒有說明支援「不切換混打」。m1–m3 只記錄打出什麼，不判斷好壞。
