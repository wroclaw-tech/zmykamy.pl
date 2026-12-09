import { escapeHtml } from "./html";

type PasswordResetEmail = {
  code: string;
  expiresInMinutes: number;
};

export const renderPasswordResetEmail = ({ code, expiresInMinutes }: PasswordResetEmail) => {
  const subject = `Kod do zmiany hasła: ${code}`;
  const text = [
    "Ktoś (miejmy nadzieję, że Ty) poprosił o zmianę hasła do konta w aplikacji Zmykamy.",
    "",
    `Twój kod: ${code}`,
    "",
    `Wpisz go w aplikacji, żeby ustawić nowe hasło. Kod jest ważny przez ${expiresInMinutes} minut.`,
    "",
    "Jeśli to nie Ty, po prostu zignoruj tę wiadomość. Twoje hasło się nie zmieni.",
  ].join("\n");
  const html = `<!doctype html>
<html lang="pl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(subject)}</title>
</head>
<body style="margin:0;padding:0;background:#f5f2eb;font-family:-apple-system,system-ui,'Segoe UI',Helvetica,Arial,sans-serif;color:#1c1c1e">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f5f2eb;padding:32px 16px">
<tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;background:#ffffff;border-radius:26px;padding:32px 28px">
<tr><td>
<p style="margin:0 0 8px;font-size:13px;font-weight:600;letter-spacing:0.3px;color:#6c6c70">ZMIANA HASŁA</p>
<h1 style="margin:0 0 16px;font-size:26px;line-height:1.2;color:#1c1c1e">Twój kod do zmiany hasła</h1>
<p style="margin:0 0 24px;font-size:16px;line-height:1.5">Wpisz ten kod w aplikacji Zmykamy, żeby ustawić nowe hasło.</p>
<p style="margin:0 0 24px;font-size:36px;font-weight:700;letter-spacing:8px;font-family:ui-monospace,Menlo,Consolas,monospace;color:#1a4da8">${escapeHtml(code)}</p>
<p style="margin:0;font-size:13px;line-height:1.5;color:#6c6c70">Kod jest ważny przez ${expiresInMinutes} minut.</p>
</td></tr>
</table>
<p style="margin:16px 0 0;font-size:12px;color:#6c6c70">Jeśli to nie Ty, po prostu zignoruj tę wiadomość. Twoje hasło się nie zmieni.</p>
</td></tr>
</table>
</body>
</html>`;
  return { subject, html, text };
};
