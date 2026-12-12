# ssh_hello

SSH 互動式登入時顯示伺服器狀態、連線資訊及自訂 ASCII 藝術字。

## 安裝

適用於 Linux、Bash 與常見 GNU 系統工具；登入歷史及工作階段統計需要 systemd。

```bash
curl -fSL https://raw.githubusercontent.com/caozheliang/ssh_hello/main/ssh_info.sh -o ssh_info.sh
sudo bash ssh_info.sh
```

安裝前建議先檢閱下載的程式碼。安裝器會嘗試透過 apt、dnf、yum 或 pacman 安裝選用的 figlet；若無法安裝，則使用純文字。

## 自動化部署

```bash
sudo bash ssh_info.sh --banner de-3 --color purple --disk / --disk /data --non-interactive
```

色彩支援 red、green、yellow、blue、purple、cyan、white。可重複指定 --disk，預設為根目錄。

## 更新與解除安裝

重新執行安裝器即可更新；安裝器會先檢查語法，再原子替換 /etc/profile.d/ssh_hello.sh。

```bash
sudo bash ssh_info.sh --uninstall
```

## 統計說明

- CPU 使用率採用 /proc/stat 的 200 毫秒取樣。
- 儲存空間以 MiB 顯示，低於 10% 或 5% 時警告。
- 登入歷史依 journal 中的使用者、來源 IP 及連接埠辨識；無法確認時顯示「無法取得」。
- 驗證失敗次數為兩次成功驗證之間可見的 SSH 失敗日誌事件數，並非獨立連線數。
- SSH 工作階段透過 loginctl 統計，不等同 TCP 連線數。
- 日誌讀取權限、保留期限及 SSH 日誌等級會影響統計結果。
- 僅在互動式 SSH 終端顯示，不應干擾 SCP、rsync 或遠端命令。

## 驗證

```bash
bash -n ssh_info.sh
ssh server 'echo OK'
```

重新連線 SSH 查看面板。非互動式命令應僅輸出 OK。
