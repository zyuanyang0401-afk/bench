# BENCH 球隊管理：Google 登入版架設說明

照著做大約 **30 分鐘**，不需要會寫程式，全部免費。完成後會有一個像
`https://你的帳號.github.io/bench/` 的網址，隊友用 Google 帳號登入、輸入邀請碼，教練按同意就能用。

**需要準備：** 一個 Google 帳號、一個 GitHub 帳號（沒有的話到 github.com 免費註冊）。

**這包檔案裡有：**

| 檔案 | 用途 |
|---|---|
| `index.html` | 網站本體 |
| `config.js` | **唯一要改的檔案**：填入 Supabase 的網址和金鑰 |
| `assets/ntnu-logo.png` | 師大男籃隊徽 |
| `supabase/schema.sql` | 建立資料庫和權限規則（貼到 Supabase 執行一次） |
| `supabase/seed_ntnu.sql` | 把舊系統的資料搬過來（17 位球員、9 個行程、2 套戰術） |

---

## 第 1 步：建立 Supabase 專案（約 5 分鐘）

Supabase 負責三件事：Google 登入、存資料、存照片。

1. 打開 <https://supabase.com>，按 **Start your project**，用 GitHub 或 Google 登入。
2. 按 **New project**：
   - Name：`bench`
   - Database Password：按 Generate，**複製起來存好**（之後用不太到，但不要弄丟）
   - Region：選 **Northeast Asia (Tokyo)** 或 **Southeast Asia (Singapore)**，離台灣近比較快
   - 按 **Create new project**，等 1～2 分鐘。
3. 左邊選單點 **SQL Editor** → **New query**，把 `supabase/schema.sql` 整份內容貼進去，按 **Run**。
   下方出現 `Success` 就完成了。
4. 左下角 **Project Settings** → **API Keys**（舊介面叫 **API**），記下兩個值：
   - **Project URL**：像 `https://abcdefgh.supabase.co`
   - **Publishable key**：以 `sb_publishable_` 開頭（舊介面叫 **anon public**）
   - ⚠️ 不要用 **secret** 或 **service_role** 那一把
5. 用記事本打開 `config.js`，把兩個值貼進去取代 `YOUR-...`，存檔：

```js
window.BENCH_CONFIG = {
  SUPABASE_URL: 'https://abcdefgh.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_xxxxxxxx'
};
```

> 這兩個值本來就是設計給網頁公開使用的，放到 GitHub 上沒問題。資料安全靠第 3 步貼的權限規則：沒有加入球隊的人，就算拿到這兩個值也讀不到任何資料。

---

## 第 2 步：把網站放上 GitHub Pages（約 5 分鐘）

1. 登入 <https://github.com>，右上角 **＋** → **New repository**：
   - Repository name：`bench`
   - 選 **Public**（免費帳號的 Pages 需要公開 repo；公開的只有程式碼，球隊資料不在這裡）
   - 按 **Create repository**
2. 在新 repo 頁面點 **uploading an existing file**，把這包**所有檔案和資料夾**（`index.html`、`config.js`、`README.md`、`assets` 資料夾、`supabase` 資料夾）一起拖進去，按 **Commit changes**。
3. 到 repo 的 **Settings** → 左邊 **Pages**：
   - Source：**Deploy from a branch**
   - Branch：選 **main**，資料夾選 **/ (root)**，按 **Save**
4. 等 1～2 分鐘，重新整理這一頁，上方會出現網址：
   `https://你的帳號.github.io/bench/` ← **記下來，後面要用**

這時打開網址會看到登入頁，但還不能登入，因為 Google 登入還沒設定。

---

## 第 3 步：設定 Google 登入（約 15 分鐘）

### 3-1 先從 Supabase 複製回呼網址

Supabase 後台 → **Authentication** → **Sign In / Providers**（或 **Providers**）→ 點 **Google** →
複製 **Callback URL (for OAuth)**，長得像：
`https://abcdefgh.supabase.co/auth/v1/callback`

這頁先不要關。

### 3-2 在 Google Cloud 建立登入用的憑證

1. 打開 <https://console.cloud.google.com>，上方專案選單 → **新增專案**，名稱填 `BENCH`，建立後切換到這個專案。
2. 搜尋列輸入 **Google Auth Platform**（或左邊選單「API 和服務」→「OAuth 同意畫面」），按 **開始使用 / Get started**：
   - 應用程式名稱：`師大男籃 BENCH`
   - 使用者支援電子郵件：選你的 Gmail
   - 目標對象 Audience：選 **外部 External**
   - 聯絡資訊：填你的 Gmail → 同意條款 → **建立**
3. 左邊 **用戶端 Clients** → **建立用戶端 Create client**：
   - 應用程式類型：**網頁應用程式 Web application**
   - 名稱：`BENCH 網站`
   - **已授權的 JavaScript 來源**：新增 `https://你的帳號.github.io`（注意：**結尾不要加** `/bench`）
   - **已授權的重新導向 URI**：新增 3-1 複製的 Supabase 回呼網址
   - 按 **建立**，畫面會顯示 **用戶端 ID** 和 **用戶端密鑰**，兩個都複製起來
4. 左邊 **目標對象 Audience** → 發布狀態按 **發布應用程式 Publish app** → 確認。
   - 沒發布的話只有「測試使用者」能登入，隊友會被擋。
   - 這個網站只用到名字、Email、大頭貼這些基本資料，發布**不需要 Google 審核**。

### 3-3 回到 Supabase 啟用 Google

1. 回到 3-1 那頁（Google provider），打開 **Enable Sign in with Google**。
2. **Client ID** 貼上用戶端 ID，**Client Secret** 貼上用戶端密鑰 → **Save**。
3. 左邊 **Authentication** → **URL Configuration**：
   - **Site URL**：填 `https://你的帳號.github.io/bench/`
   - **Redirect URLs** → **Add URL**：填 `https://你的帳號.github.io/bench/**`（結尾兩個星號）→ Save

---

## 第 4 步：第一次登入，搬入舊資料（約 3 分鐘）

> ⚠️ 一定要**你自己第一個登入**。第一個登入的帳號會成為師大男籃的教練。

1. 打開 `https://你的帳號.github.io/bench/`，按 **使用 Google 帳號登入**，選你的帳號。
   登入後會看到「建立新球隊 / 用邀請碼加入」，**先不要按**。
2. 回到 Supabase **SQL Editor** → **New query**，把 `supabase/seed_ntnu.sql` 整份貼上 → **Run**。
   下方顯示 `匯入完成：28 筆資料` 就成功了。
3. 回到網站重新整理，就會看到「國立臺灣師範大學一般組男籃」，名單、行程、戰術都在。

邀請碼沿用舊的 **XV2Z9Y**，可以在「名單」頁按「換一組」更換。

---

## 第 5 步：邀請隊友

1. 把網站網址和邀請碼傳到球隊群組。
2. 隊友打開網址 → Google 登入 → 在「用邀請碼加入」輸入邀請碼 → 送出申請。
3. 你到 **名單** 頁的「成員與權限」，會看到「申請加入」，按 **同意**。
4. 隊友被同意後第一次進網站，總覽頁上方會問「你是名單上的哪一位？」，選自己的名字就完成對應；之後出缺席會顯示背號和名單上的名字，名單上也會標示「已加入」。選錯了，教練可以在「成員與權限」每個人底下的選單改。
5. 想讓助教也能管理，在他的名字旁按 **設為教練**。

**權限一覽：**

| | 教練 | 球員 |
|---|---|---|
| 看所有資料 | ✓ | ✓ |
| 回覆自己的出缺席 | ✓ | ✓ |
| 寫筆記（改自己的） | ✓ | ✓ |
| 名單、行程、戰術、提醒、照片、球隊設定 | ✓ | 只能看 |
| 核准申請、移除成員、改角色 | ✓ | — |

沒加入球隊、或申請還沒核准的人，什麼資料都看不到。照片和隊徽存在私人空間，網址一小時後就失效。

---

## 常見問題

**按 Google 登入後出現 `Error 400: redirect_uri_mismatch`**
3-2 的「已授權的重新導向 URI」要和 Supabase 的 Callback URL **一字不差**（https、結尾 `/callback`）。

**登入後跳到 `localhost` 或空白頁**
3-3 的 **Site URL** 和 **Redirect URLs** 沒填對：Site URL 結尾是 `/bench/`，Redirect URLs 結尾是 `/bench/**`。

**出現「網站還沒設定好」**
`config.js` 還是 `YOUR-...`。在 GitHub 上點 `config.js` → 鉛筆圖示編輯 → 貼上正確的值 → Commit，等 1 分鐘再重新整理。

**隊友登入時看到「這個應用程式尚未經過驗證」或被擋**
3-2 第 4 點的 **發布應用程式** 沒按。

**執行 seed_ntnu.sql 出現「還沒有人登入過」**
先做第 4 步的第 1 點，用你的 Google 帳號登入網站一次。

**網站打不開，Supabase 顯示 Paused**
免費方案的專案**連續一週沒人使用會被暫停**。到 Supabase 後台按 **Restore / Resume** 就恢復，資料不會不見。球隊每週都有人在用就不會發生。

**以後想改網站**
在 GitHub 上直接編輯檔案或重新上傳覆蓋，存檔後 1～2 分鐘生效。

---

### 免費方案夠用嗎？

Supabase 免費方案每個月可以有 5 萬名使用者、500 MB 資料庫、1 GB 照片空間，一支或好幾支球隊都綽綽有餘。GitHub Pages 對公開 repo 免費。
