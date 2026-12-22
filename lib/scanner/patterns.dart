// Keep these patterns in the same order as the v2 extractor and layout parser.
final reCompanySuffix = RegExp(
  r'\b(?:SDN\.?\s*BHD\.?|SENDIRIAN\s+BERHAD|BHD\.?|BERHAD|ENTERPRISE|ENT\.?|PERNIAGAAN|TRADING|STORE|SUPERMARKET|HYPERMARKET|MART|RESTAURANT|RESTORAN|CAFE|CAFÉ|KAFE|BISTRO|BAKERY|PHARMACY|FARMASI|CLINIC|KLINIK|OPTICAL|BOOKSHOP|STATIONERY|PLT|LLP|HOLDINGS|RESOURCES|SERVICES|VENTURES|MARKETING|CONVENIENCE|HARDWARE|AUTO|PETROL|STATION)\b',
  caseSensitive: false,
);
final reAddressHint = RegExp(
  r'\b(?:NO\.?\s*\d+|LOT\s*[A-Z0-9\-]+|JALAN|JLN\.?|LORONG|LRG\.?|TAMAN|TMN\.?|BANDAR|BDR\.?|PERSIARAN|LEBUH|SEKSYEN|SEK\.?|SECTION|KAMPUNG|KG\.?|BLOK|BLOCK|LEVEL|FLOOR|ARAS|TINGKAT|PLAZA|MALL|COMPLEX|KOMPLEKS|WISMA|MENARA|CENTRE|CENTER|SQUARE|AVENUE|PARK|HEIGHTS|SELANGOR|KUALA\s*LUMPUR|WILAYAH\s*PERSEKUTUAN|JOHOR|PENANG|PULAU\s*PINANG|PERAK|KEDAH|KELANTAN|TERENGGANU|PAHANG|MELAKA|MALACCA|NEGERI\s*SEMBILAN|SABAH|SARAWAK|PERLIS|PUTRAJAYA|LABUAN|MALAYSIA|PETALING\s*JAYA|SHAH\s*ALAM|SUBANG|KLANG|CHERAS|AMPANG|PUCHONG|KAJANG|BANGI|GOMBAK|SEPANG|CYBERJAYA|RAWANG|BATANG\s*KALI|SETAPAK|SERDANG|IPOH|SKUDAI|BUTTERWORTH|KUANTAN|SEREMBAN|ALOR\s*SETAR|KOTA\s*BHARU|SS\s*\d+|USJ\s*\d+)\b',
  caseSensitive: false,
);
final rePostcode = RegExp(r'\b\d{5}\b');
final reHeaderNoise = RegExp(
  r'\b(?:TEL|TELEFON|PHONE|FAX|H/?P|EMAIL|E-MAIL|WWW\.|HTTP|CO\.?\s*(?:REG|NO)|COMPANY\s*(?:REG|NO)|REG\.?\s*NO|ROC|ROB|SSM|GST\s*(?:REG|NO|ID)|SST\s*(?:REG|NO|ID)|TAX\s*INVOICE|SIMPLIFIED\s*TAX|OFFICIAL\s*RECEIPT|RESIT\s*RASMI|CASH\s*BILL|CASH\s*SALES?|CASHIER|JURUWANG|STAFF|OPERATOR|SERVER|TERMINAL|POS\s*ID|MEMBER|TABLE|PAX|WELCOME|SELAMAT\s*DATANG|ORDER\s*NO|TRANS\s*NO|BILL\s*NO|RCPT\s*NO|RECEIPT\s*NO|INVOICE\s*NO|INVOICE\s*#|INV\s*NO|DOC\s*NO|CHECK\s*NO|CHK\s*NO|THANK\s*YOU|TERIMA\s*KASIH|GOODS\s*SOLD|NO\s*REFUND|CUSTOMER\s*COPY)\b',
  caseSensitive: false,
);
final reSsm = RegExp(
  r'\(\s*\d{4,7}\s*-\s*[A-Z]\s*\)|\b(?:19\d{2}|20\d{2})0[1-9]\d{6}\b|\b\d{5,7}-[A-Z]\b',
);
final reSeparator = RegExp(r'^[\-=*_~\s.|/:]{3,}$');
final reDateIso = RegExp(
  r'(?<!\d)(20\d{2})\s*[/.\-]\s*(\d{1,2})\s*[/.\-]\s*(\d{1,2})(?!\d)',
);
final reDateNum = RegExp(
  r'(?<!\d)([0-3]?\d)\s*[/.\-]\s*([0-1]?\d)\s*[/.\-]\s*(20\d{2}|19\d{2}|\d{2})(?!\d)',
);
final reDateTxt = RegExp(
  r'(?<!\d)([0-3]?\d)[\s\-/.]*(JAN|FEB|MAR|APR|MAY|MEI|JUN|JUL|AUG|OGO|SEP|OCT|OKT|NOV|DEC|DIS)[A-Z]*[\s\-/.,]*(20\d{2}|19\d{2}|\d{2})(?!\d)',
  caseSensitive: false,
);
final reDateMonthFirst = RegExp(
  r'\b(JAN|FEB|MAR|APR|MAY|MEI|JUN|JUL|AUG|OGO|SEP|OCT|OKT|NOV|DEC|DIS)[A-Z]*[\s\-/.,]+([0-3]?\d)[\s\-/.,]+(20\d{2}|19\d{2}|\d{2})(?!\d)',
  caseSensitive: false,
);
final reDateKeyword = RegExp(
  r'\b(?:DATE|TARIKH|DT|DATED|TIME|MASA)\b',
  caseSensitive: false,
);
final reMoneyCand = RegExp(
  r'(?:^|[\s:(\[])(?:(?:RM|MYR|\$)\s*)?(-?\d{1,6}(?:,\d{3})*[.,]\d{2})(?=$|[\s)\],A-Za-z*#+%])',
  caseSensitive: false,
);
final reRmPrefix = RegExp(r'(?:RM|MYR)\s*$', caseSensitive: false);
final reMoneySplit = RegExp(r'(-?\d{1,5})[.,\s]\s*(\d{2})\b');
final reGrandTotal = RegExp(
  r'\b(?:GRAND\s*TOTAL|NETT?\s*TOTAL|TOTAL\s*(?:AMOUNT|PAYABLE|DUE|SALES?|INCL\w*|AMT|MYR|RM|AFTER|TO\s*PAY)|AMOUNT\s*(?:DUE|PAYABLE|PAID|TOTAL)|NET\s*AMT|AMT\s*DUE|TOTAL\s*\(?\s*(?:RM|MYR)\s*\)?|TOTAL|TOTAI|T0TAL|LOTAL|FATAL|JOTAL|TTL|JUMLAH\s*BESAR|JUMLAH(?:\s*RM)?|BAYARAN)\b',
  caseSensitive: false,
);
final reTotalIncl = RegExp(
  r'INCL\.?\s*(?:GST|SST|TAX)|AFTER\s*ROUND|ROUNDED|PAYABLE',
  caseSensitive: false,
);
final reTotalExcl = RegExp(
  r'EXCL\.?\s*(?:GST|SST|TAX)|BEFORE\s*(?:GST|SST|TAX|ROUND)',
  caseSensitive: false,
);
final reSubtotal = RegExp(
  r'\b(?:SUB[\s\-]*TOTAL|SUBTTL|SUBTAL|SUBLOTAL|SUBIETAL|SUB[\s\-]*TTL|JUMLAH\s*KECIL)\b',
  caseSensitive: false,
);
final reCash = RegExp(
  r'\b(?:CASH|TUNAI|TENDER(?:ED)?|PAID|PAYMENT|CARD|CREDIT|DEBIT|VISA|MASTER(?:CARD)?|AMEX|DUITNOW|TNG|TOUCH\s*N\s*GO|E-?WALLET|GRABPAY|BOOST|SHOPEEPAY|MAYBANK|CIMB|QR\s*PAY|CASH\s*RECEIVED|AMT\s*TENDERED)\b',
  caseSensitive: false,
);
final reChange = RegExp(
  r'\b(?:CHANGE|CHARIGE|CHNG|BAKI|BALANCE\s*RETURN|CASH\s*BACK)\b',
  caseSensitive: false,
);
final reTax = RegExp(
  r'(?:\b[S5][S5][T7]\b|\bG[S5][T7]\b|\bSERVICE\s*TAX\b|\bSALES\s*TAX\b|\bCUKAI\b|\bVAT\b|\bTAX\b(?!\s*INVOICE)|\b\d{1,2}\s*%\s*(?:GST|SST|TAX)?\b)',
  caseSensitive: false,
);
final reService = RegExp(
  r'\b(?:SERVICE\s*CHG|SERVICE\s*CHARGE|SVC\s*CHG|CAJ\s*PERKHIDMATAN|S\.?C\.?)\b',
  caseSensitive: false,
);
final reRounding = RegExp(
  r'\b(?:ROUNDING|ROUND\s*ADJ\w*|ROUND\b|PELARASAN|GENAPAN)\b',
  caseSensitive: false,
);
final reDiscount = RegExp(
  r'\b(?:DISC(?:OUNT)?|DISKAUN|SAVING|SAVINGS|SAVED|PROMO|REBATE|VOUCHER|LESS)\b',
  caseSensitive: false,
);
final reNonMoneyTotal = RegExp(
  r'\b(?:TOTAL\s*(?:QTY|QUANTITY|ITEMS?|UNITS?|PCS?|SAVING|SAVED|POINTS?|DISC\w*|TAX|GST|SST)|ITEM\s*COUNT|QTY\s*TOTAL|NO\.?\s*OF\s*ITEMS?|BIL\.?\s*BARANG)\b',
  caseSensitive: false,
);
final reQtyUnitRow = RegExp(
  r'\b\d+(?:\.\d{1,3})?\s*[xX×*@]\s*(?:RM)?\s*\d+[.,]\d{2}\b',
);
final reItemHdr = RegExp(
  r'\b(?:QTY|DESCRIPTION|DESC|U/?PRICE|UNIT\s*PRICE|AMOUNT|ITEM|BARANG|HARGA)\b',
  caseSensitive: false,
);
final ssmNew = RegExp(r'\b(19\d{2}|20\d{2})0[1-9]\d{6}\b');
final ssmOld = RegExp(r'\b\d{5,7}-[A-Z]\b');
final tinRe = RegExp(r'\b[A-Z]\d{2}-\d{4}-\d{8}\b');
final taxFlag = RegExp(
  r'^(?:SR|TX|ZR|OS|ES|SST|[SZTEN\*\#%+])$',
  caseSensitive: false,
);
final currency = RegExp(r'^(?:RM|MYR|\$)$', caseSensitive: false);
final separator = RegExp(r'^[\-=*_~\s.|/:]{3,}$');
final tableWords = RegExp(
  r'\b(?:NO|QTY|QUANTITY|ITEM|ITEMS|DESC|DESCRIPTION|PRODUCT|PARTICULARS|U/?PRICE|UNIT|PRICE|AMT|AMOUNT|TOTAL|RM|MYR|KUANTITI|HARGA|JUMLAH|BARANG)\b',
  caseSensitive: false,
);
final headerMeta = RegExp(
  r'\b(?:TEL|TELEFON|PHONE|FAX|H/?P|EMAIL|E-MAIL|WWW|HTTP|CASHIER|JURUWANG|STAFF|SERVER|OPERATOR|POS|TERMINAL|COUNTER|TABLE|MEJA|PAX|MEMBER|LOYALTY|GST\s*REG|SST\s*REG|SST\s*(?:ID|NO)|GST\s*(?:ID|NO)|CO\.?\s*(?:REG|NO)|COMPANY\s*(?:REG|NO)|REG\.?\s*NO|ROC|TIME|MASA|TAX\s*INVOICE|OFFICIAL\s*RECEIPT|RESIT\s*RASMI|CASH\s*SALES?|WELCOME|SELAMAT\s*DATANG)\b',
  caseSensitive: false,
);
final addressHint = RegExp(
  r'\b(?:JALAN|JLN|LORONG|LRG|TAMAN|TMN|LOT|BLOK|BLOCK|LEVEL|ARAS|TINGKAT|PERSIARAN|BANDAR|KAMPUNG|KG|SEKSYEN|SECTION|PLAZA|MALL|CENTRE|CENTER|KOMPLEKS|WISMA|MENARA|KUALA\s*LUMPUR|SELANGOR|JOHOR|PENANG|PULAU\s*PINANG|PERAK|KEDAH|KELANTAN|TERENGGANU|PAHANG|MELAKA|MALACCA|NEGERI\s*SEMBILAN|SABAH|SARAWAK|PERLIS|PUTRAJAYA|LABUAN|MALAYSIA|PETALING\s*JAYA|SHAH\s*ALAM|SUBANG|KLANG|CHERAS|AMPANG|PUCHONG|KAJANG|SS\d+|USJ\s*\d+)\b|\b\d{5}\b|\bNO\.?\s*\d+|,',
  caseSensitive: false,
);
final companySuffix = RegExp(
  r'\b(?:SDN\.?\s*BHD\.?|BHD|BERHAD|ENTERPRISE|ENT|TRADING|PLT|\(M\)|\(MALAYSIA\))\b',
  caseSensitive: false,
);
final invoiceRe = RegExp(
  r'(?:\b(?:[1Il]N[VYW](?:[O0][1Il][CG]E|[O0][1Il]S)?|RECEIPT|RESIT|BILL|BIL|REF|DOC|TRANS(?:ACTION)?|TRX|ORDER|CHECK|CHK|SLIP|RCPT|SO)\s*(?:NO|NUM|NUMBER|#|ID)?\.?|\bNO\.?\s*(?:RESIT|INVOIS|BIL))\s*[:#.;\-]*\s*([A-Za-z0-9][A-Za-z0-9\-—–/]{2,})',
  caseSensitive: false,
);
final dateIso = RegExp(
  r'(?<!\d)(20\d{2})\s*[/.\-]\s*(\d{1,2})\s*[/.\-]\s*(\d{1,2})(?!\d)',
);
final dateNum = RegExp(
  r'(?<!\d)(\d{1,2})\s*[/.\-]\s*(\d{1,2})\s*[/.\-]\s*(\d{2,5})(?!\d)',
);
final dateTxt = RegExp(
  r'(?<!\d)(\d{1,2})[\s\-/.]*(JAN|FEB|MAR|APR|MAY|MEI|JUN|JUL|AUG|OGO|SEP|OCT|OKT|NOV|DEC|DIS)[A-Z]*[\s\-/.,]*(\d{2,4})',
  caseSensitive: false,
);
final timeRe = RegExp(
  r'(?<!\d)([01]?\d|2[0-3])\s*[:.]\s*([0-5]\d)(?:\s*[:.]\s*[0-5]\d)?\s*(AM|PM)?',
  caseSensitive: false,
);
final qtyExpr = RegExp(
  r'(?<![\d.])(\d{1,4}(?:\.\d{1,3})?)\s*(?:[xX×*@]|PCS?|UNITS?|EA)\s*(?:[xX@]\s*)?(?:RM|MYR)?\s*([0-9oOsSlI]{1,6}[.,][0-9oOsSlI]{2})(?!\d)',
  caseSensitive: false,
);
final nonMoneyTotal = RegExp(
  r'\b(?:TOTAL\s*(?:[QO0A]T[YV]|QUANTITY|ITEMS?|UNITS?|PCS|SAVING|SAVED|POINTS?)|ITEM\s*COUNT|NO\.?\s*OF\s*ITEMS?|QTY\s*TOTAL|BIL\.?\s*BARANG)\b',
  caseSensitive: false,
);
final footer = RegExp(
  r'\b(?:CASH|TUNAI|TENDER(?:ED)?|CHANGE|BAKI|PAID|PAYMENT|CREDIT\s*CARD|DEBIT\s*CARD|CARD|VISA|MASTER\s*CARD|AMEX|DUITNOW|TOUCH\s*N\s*GO|TNG|E-?WALLET|GRABPAY|BOOST|SHOPEEPAY|APPROVAL|THANK\s*YOU|TERIMA\s*KASIH|GOODS\s*SOLD|NO\s*REFUND|PLEASE\s*COME|CUSTOMER\s*COPY|BARANG\s*YANG\s*DIBELI)\b',
  caseSensitive: false,
);
final keys = {
  'cash_paid': RegExp(
    r'^(?:CASH(?: PAID| TENDERED)?|TUNAI|TENDER)\b',
    caseSensitive: false,
  ),
  'change': RegExp(r'^(?:CHANGE|CHARIGE|BAKI)\b', caseSensitive: false),
  'subtotal': RegExp(
    r'\b(?:SUB[\s\-]*TOTAL|SUBTTL|SUBTAL|SUBLOTAL|SUBIETAL|SUB\s*TTL|JUMLAH\s*KECIL|TOTAL\s*EXCL\w*)\b',
    caseSensitive: false,
  ),
  'discount': RegExp(
    r'\b(?:TOTAL\s*DISC(?:OUNT)?|BILL\s*DISC(?:OUNT)?|DISKAUN\s*BIL)\b',
    caseSensitive: false,
  ),
  'service': RegExp(
    r'\b(?:SERVICE\s*CHARGE|SVC\s*CHG|SERV(?:ICE)?\s*CHG|CAJ\s*PERKHIDMATAN|S\.?\s*C\.?\s*\d+\s*%)',
    caseSensitive: false,
  ),
  'rounding': RegExp(
    r'\b(?:ROUNDING|ROUND(?:ING)?\s*ADJ\w*|PELARASAN|GENAPAN|ADJUSTMENT)\b',
    caseSensitive: false,
  ),
  'tax': RegExp(
    r'(?:\b[S5][S5][T7]\b|\bG[S5][T7]\b|\bSERVICE\s*TAX\b|\bSALES\s*TAX\b|\bTAX\b(?!\s*INVOICE)|\bCUKAI\b)',
    caseSensitive: false,
  ),
  'total': RegExp(
    r'\b(?:GRAND\s*TOTAL|NETT?\s*TOTAL|TOTAL\s*(?:AMOUNT|PAYABLE|DUE|SALES?|INCL\w*)|AMOUNT\s*DUE|TOTAL|JUMLAH(?:\s*BESAR)?|TTL)\b',
    caseSensitive: false,
  ),
};
