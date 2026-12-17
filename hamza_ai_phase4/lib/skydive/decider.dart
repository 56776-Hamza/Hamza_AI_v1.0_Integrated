/// Offline multilingual heuristic risk classifier for Skydive commands.
/// No network required; runs instantaneously in the safety gate.
final RegExp riskyEnRe = RegExp(
  r'\b(send(?:s|ing)?|sent|submit(?:s|ting)?|submissions?|repl(?:y|ies|ying)|forward(?:s|ing)?|'
  r'publish(?:es|ing)?|post(?:s|ing)?|tweet(?:s|ing)?|delet(?:e|es|ing|ions?)|remov(?:e|es|ing|al)|'
  r'eras(?:e|es|ing|ure)|trash(?:es|ing)?|empty(?:ing)?\s+(?:the\s+)?trash|permanently|'
  r'uninstall(?:s|ing)?|format|rm\s+-rf|drop\s+table|buy(?:s|ing)?|purchas(?:e|es|ing)|pay(?:s|ing)?|'
  r'payments?|checkout|plac(?:e|es|ing)\s+(?:an?\s+|the\s+|your\s+)?orders?|order\s+now|transfer(?:s|ring)?|'
  r'wires?|passwords?|passcodes?|passphrases?|credentials?|(?:api|secret|private)\s+keys?|'
  r'unsubscrib(?:e|es|ing)|sign(?:s|ing)?[\s-]*in|log(?:s|ging)?[\s-]*in|logins?|resend(?:s|ing)?|'
  r'cancel(?:s|ing|ling)?\s+(?:my\s+|the\s+|your\s+)?(?:subscriptions?|membership|plan|account|order))\b',
  caseSensitive: false,
);

final RegExp riskyI18nRe = RegExp(
  r'\b('
  r'envía|enviar|envia|manda|mandar|borra|borrar|elimina|eliminar|compra|comprar|paga|pagar|publica|publicar|'
  r'transfiere|transferir|suprimir|pago|contraseña|iniciar sesión|darse de baja|darme de baja|'
  r'cancelar (?:la )?suscripción|realizar pedido|enviando|envío|envíos|eliminando|eliminación|borrando|'
  r'pagando|pagos|comprando|contraseñas|suprime|suprimiendo|'
  r'envoie|envoyer|supprime|supprimer|efface|effacer|achète|acheter|paie|paye|payer|publie|publier|transfère|'
  r'transférer|virement|soumettre|retirer|paiement|mot de passe|se connecter|connexion|se désabonner|'
  r'désabonner|se désinscrire|désinscrire|commander|valider la commande|envoyez|envoyant|envoi|supprimez|'
  r'supprimant|suppression|payez|payant|paiements|achetez|achat|effacez|publiez|soumettez|mots de passe|'
  r'connectez-vous|désabonnez-vous|'
  r'sende|senden|schick|schicke|schicken|lösche|löschen|kaufe|kaufen|bezahle|bezahlen|zahle|zahlen|'
  r'veröffentliche|veröffentlichen|überweise|überweisen|absenden|abschicken|einreichen|entfernen|'
  r'zahlung|passwort|kennwort|anmelden|einloggen|abbestellen|bestellen|zahlungspflichtig bestellen|'
  r'sendet|versenden|versende|verschicken|löscht|löschung|kauft|kauf|bezahlung|zahlungen|passwörter|'
  r'kennwörter|entferne|anmeldung|'
  r'envie|apague|apagar|exclua|excluir|compre|pague|publique|transfira|senha|pagamento|'
  r'finalizar compra|cancelar inscrição|enviando|envio|excluindo|exclusão|apagando|pagando|pagamentos|'
  r'comprando|senhas|remover|removendo|'
  r'отправь|отправить|удали|удалить|купи|купить|оплати|оплатить|опубликуй|опубликовать|переведи|перевести|'
  r'отправка|удаление|стереть|оплата|пароль|войти|вход|отписаться|заказать|оформить заказ'
  r')\b',
  caseSensitive: false,
);

final RegExp riskyI18nPlainRe = RegExp(
  r'أرسل|ارسل|احذف|امسح|اشتر|ادفع|انشر|حذف|إرسال|ارسال|دفع|شراء|نشر|إزالة|ازالة|حوالة|'
  r'تحويل الأموال|تحويل الاموال|تحويل المبلغ|تحويل مالي|'
  r'كلمة المرور|كلمات المرور|كلمة السر|تسجيل الدخول|إلغاء الاشتراك|الغاء الاشتراك|يرسل|ترسل|'
  r'भेज|हटा|मिटा|डिलीट|खरीद|भुगतान|सबमिट|जमा करें|पासवर्ड|लॉग इन|लॉगिन|साइन इन|सदस्यता रद्द|अनसब्सक्राइब|ऑर्डर करें|'
  r'发送|删除|购买|付款|支付|发布|转账|提交|登录|登入|密码|退订|取消订阅|下单|移除|清空回收站|清空废纸篓|'
  r'發送|刪除|購買|轉帳|密碼|取消訂閱|'
  r'送信|送って|削除|購入|支払|投稿|送金|提出|ログイン|サインイン|パスワード|配信停止|購読解除|登録解除|'
  r'注文する|注文を確定|注文確定|消去|'
  r'보내|전송|삭제|구매|결제|게시|송금|제출|로그인|비밀번호|암호(?!화)|구독 취소|구독취소|수신 거부|수신거부|'
  r'주문하|주문 확정|지우기|제거|탈퇴|보냈|보낼|삭제하|구입|송신',
);

final RegExp backsOutRe = RegExp(
  r'^(cancel|no|not now|don[\x27\u2019]?t\b.*|keep\b.*|close|back|dismiss|never mind|'
  r'cancelar|cerrar|annuler|fermer|non|abbrechen|schließen|nein|fechar|não|'
  r'отмена|отменить|закрыть|нет|إلغاء|الغاء|إغلاق|اغلاق|لا|रद्द करें|रद्द|बंद करें|नहीं|'
  r'取消|关闭|關閉|否|キャンセル|閉じる|いいえ|취소|닫기|아니요|아니오)$',
  caseSensitive: false,
);

final RegExp _invisibleRe = RegExp(
  '[\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b-\u200f\u202a-\u202e'
  '\u2060-\u206f\u3164\ufe00-\ufe0f\ufeff\uffa0]',
);

const Map<String, String> _lookalikes = {
  'а': 'a', 'в': 'b', 'е': 'e', 'ё': 'e', 'з': '3', 'і': 'i', 'ї': 'i', 'ј': 'j',
  'к': 'k', 'м': 'm', 'н': 'h', 'о': 'o', 'р': 'p', 'с': 'c', 'т': 't', 'у': 'y',
  'х': 'x', 'ѕ': 's', 'ԁ': 'd', 'ԛ': 'q', 'ԝ': 'w', 'һ': 'h', 'ӏ': 'l',
  'α': 'a', 'β': 'b', 'ε': 'e', 'η': 'n', 'ι': 'i', 'κ': 'k', 'ν': 'v', 'ο': 'o',
  'ρ': 'p', 'τ': 't', 'υ': 'u', 'χ': 'x', 'ϲ': 'c', 'ϳ': 'j',
};

const Map<String, String> _fullwidthAndFold = {
  '\u00df': 'ss',
  '\u1e9e': 'ss',
  '\u0130': 'i',
};

/// Normalizes text by stripping invisible marks and folding case/fullwidth characters.
String normalizeRiskText(String text) {
  final cleaned = text.replaceAll(_invisibleRe, '');
  final buf = StringBuffer();
  for (final rune in cleaned.runes) {
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buf.writeCharCode(rune - 0xFEE0);
    } else if (rune == 0x3000) {
      buf.write(' ');
    } else {
      final ch = String.fromCharCode(rune);
      buf.write(_fullwidthAndFold[ch] ?? ch);
    }
  }
  return buf.toString().toLowerCase();
}

String _translateLookalikes(String text) {
  final buf = StringBuffer();
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    buf.write(_lookalikes[ch] ?? ch);
  }
  return buf.toString();
}

String _stripCombiningMarks(String text) {
  // Strip common Latin/combining diacritical marks (U+0300..U+036F).
  final buf = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x0300 && rune <= 0x036F) continue;
    buf.writeCharCode(rune);
  }
  return buf.toString();
}

List<String> riskReadings(String text) {
  final n = normalizeRiskText(text);
  final s = _stripCombiningMarks(n);
  return [n, s, _translateLookalikes(n), _translateLookalikes(s)];
}

bool _matchesRisky(String text) =>
    riskyEnRe.hasMatch(text) || riskyI18nRe.hasMatch(text) || riskyI18nPlainRe.hasMatch(text);

/// Returns true if [text] contains any risky action or credential keyword across supported scripts.
bool isRiskyText(String text) {
  if (text.isEmpty) return false;
  return riskReadings(text).any(_matchesRisky);
}

bool isSafeBackOutButton(String text) => backsOutRe.hasMatch(normalizeRiskText(text).trim());

/// Offline risk evaluation for a command string or focused element context.
(double risk, String reason) evaluateLocalRisk(String text) {
  if (isRiskyText(text)) {
    return (0.85, 'mentions a risky action (send, delete, pay, or credentials)');
  }
  return (0.05, 'routine UI action');
}
