# 📖 AI Tokens & Cookies Extraction Manual (DeepSeek & Google Gemini)

Yeh guide DeepSeek aur Google Gemini ke authentication tokens / cookies ko Chrome DevTools se nikal kar app mein connect karne ke liye mukammal step-by-step manual hai.

---

## 📑 Table of Contents
1. [DeepSeek Token Extraction (Local Storage)](#1-deepseek-token-extraction)
2. [Google Gemini Cookies Extraction (Application Tab)](#2-google-gemini-cookies-extraction)
3. [Gemini Alternative Extraction (Network Tab - Single Click)](#3-gemini-network-tab-alternative)
4. [App Ke Andar Paste Karne Ka Format](#4-app-ke-andar-paste-karne-ka-format)
5. [Token Verification & Troubleshooting](#5-token-verification--troubleshooting)

---

## 1. DeepSeek Token Extraction

DeepSeek apne web session ko **Local Storage** mein store karta hai.

### Steps:
1. Google Chrome mein **[https://chat.deepseek.com](https://chat.deepseek.com)** open karein aur apna account login karein.
2. Keyboard se **`F12`** press karein (ya page par Right-Click karke **Inspect** par click karein).
3. DevTools ke top bar mein **Application** tab par click karein.
   *(Agar Application tab nazar na aaye to `>>` par click karein)*.
4. Left sidebar mein scroll karein aur **Storage** ke andar:
   - **Local storage** ko expand karein (arrow par click karein).
   - **`https://chat.deepseek.com`** par click karein.
5. Samne table mein do columns honge: **Key** aur **Value**.
6. Filter box mein type karein: `userToken`
   - **Key:** `userToken`
   - **Value:** `v04+...` se shuru hone wali lambi string (jaise `v04+qNa6X5OOeivvZ9uWwBYsPF...`).
7. Is value par double-click karein ya niche preview pane se poori string copy kar lein (`Ctrl + C`).

> [!CAUTION]
> **Ghalti se bachne ki nishani:**
> - `.thumbcache_...` ya `APMPLUS...` copy **NAHI** karni. Yeh sirf cache aur analytics data hain.
> - Hamesha **`userToken`** hi copy karna hai jo **`v04+`** se start hota hai.

---

## 2. Google Gemini Cookies Extraction

Google Gemini authentication ke liye secure HTTP cookies use karta hai. Is ke liye 2 important tokens hotay hain:
1. **`__Secure-1PSID`** (Main Google user account token — starts with `g.a000...`)
2. **`__Secure-1PSIDTS`** (Timestamp security token — starts with `sidts-...`)

### Steps:
1. Chrome mein **[https://gemini.google.com](https://gemini.google.com)** open karein aur login karein.
2. Keyboard se **`F12`** dabayein.
3. Top bar se **Application** tab par click karein.
4. Left sidebar mein:
   - **Storage** ➔ **Cookies** ko expand karein.
   - **`https://gemini.google.com`** par click karein.
5. Table ke upar **Filter** box mein likhein: `1PSID`
6. Samne 2 rows aayengi:
   - **Pehli Row:** `__Secure-1PSID` (Value column mein dekhein: `g.a000...` se start hogi aur size ~167 hoga).
     - Us row par click karein.
     - Niche preview box mein poori value select karke copy kar lein.
   - **Doosri Row:** `__Secure-1PSIDTS` (Value column mein dekhein: `sidts-...` se start hogi aur size ~102 hoga).
     - Us row par click karein aur niche se poori value copy kar lein.

---

## 3. Gemini Network Tab Alternative (Single Click Shortcut)

Agar aap alag alag copy karne se bachna chahte hain to Network tab se poori cookie aik click mein nikal sakte hain:

1. `gemini.google.com` par `F12` dabayein ➔ **Network** tab mein jayein.
2. Filter button **Fetch/XHR** select karein.
3. Filter box mein likhein: `StreamGenerate` (ya box khali chhor dein).
4. Gemini chat box mein koi bhi lafz (jaise `hi`) likh kar Enter karein.
5. List mein **`StreamGenerate`** request aayegi:
   - Us request par click karein.
   - Right side par **Headers** tab mein scroll karein aur **Request Headers** section dekhein.
   - **`Cookie:`** ke aage mojood poori line ko copy kar lein (`Ctrl + C`).
   - Is line mein `__Secure-1PSID` aur `__Secure-1PSIDTS` pehle se hi `;` ke sath judi hui hoti hain!

---

## 4. App Ke Andar Paste Karne Ka Format

Mobile app khol kar **Accounts** tab par jayein:

### DeepSeek Ke Liye:
- **Field:** DeepSeek User Token
- **Format:** Direct token paste karein:
  ```text
  v04+qNa6X5OOeivvZ9uWwBYsPF+iuqO1XMWN0pwYwXmmOBRqBjElc1Fv+9HOGIuC
  ```

### Google Gemini Ke Liye:
- **Field:** Gemini API Key or Browser Cookies
- **Format (Dono cookies aik sath - Recommended):**
  ```text
  __Secure-1PSID=g.a000EgKuK...; __Secure-1PSIDTS=sidts-CjcBnJZ...
  ```
- **Format (Sirf Main Token):**
  ```text
  g.a000EgKuK...
  ```
  *(App isko automatically recognize kar legi).*

---

## 5. Token Verification & Troubleshooting

| Masla | Wajah | Hal |
| :--- | :--- | :--- |
| **DeepSeek 40003 INVALID_TOKEN** | Token expire ho gaya hai (aam tor par 1 se 3 maah baad). | Chrome mein `chat.deepseek.com` par dobara login karein aur naya `userToken` copy karein. |
| **DeepSeek 40300 MISSING_HEADER** | PoW challenge header missing hai. | Hamari app ka built-in `DeepSeekPoWSolver` isko auto handle karta hai, internet connection check karein. |
| **Gemini 401 / 403 Forbidden** | `__Secure-1PSIDTS` expire ho gaya hai ya cookie incomplete hai. | Dono cookies (`__Secure-1PSID` aur `__Secure-1PSIDTS`) ko sath paste karein ya Network tab se poori Cookie line paste karein. |
| **DevTools Mein 0 Requests Show Ho Rahi Hain** | Filter box mein koi ghalat lafz likha reh gaya hai. | Filter box ko clear (khali) karein aur `Fetch/XHR` par click karein. |

---

*Doc generated for Gravity Login / Relationship CRM Multi-AI System.*
