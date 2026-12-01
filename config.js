// 架設時只要改這個檔案：把 Supabase 後台「Project Settings → API Keys」裡的兩個值貼進來
//   SUPABASE_URL：Project URL，長得像 https://abcdefgh.supabase.co
//   SUPABASE_ANON_KEY：Publishable key（以 sb_publishable_ 開頭；舊介面叫 anon public key）
// 這兩個值本來就是給網頁用的公開金鑰，放在 GitHub 上沒關係；
// 球隊資料的保護靠資料庫的權限規則，不是靠藏這兩個值。
// ⚠️ 千萬不要貼 secret key / service_role key
window.BENCH_CONFIG = {
  SUPABASE_URL: 'https://hbwpfxuhjmxthpzqdpyz.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_080cHcASwZOZkKZmxQws2A_4lVrCAlb'
};
