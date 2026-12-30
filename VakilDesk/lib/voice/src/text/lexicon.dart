import '../model/time_window.dart';

/// Hand-curated, deterministic Marathi/Hindi/English command vocabulary.
///
/// Matching is token based. Devanagari agglutination is handled with carefully
/// chosen prefixes rather than naive substring matching, so "काम" does not
/// match "कामगार" and "कल" does not match "कलेक्टर".
final class Lexicon {
  const Lexicon._();

  static const List<String> _hearingStems = <String>[
    'सुनावण',
    'सुनवाई',
    'सुनवायी',
    'पेशी',
    'hearing',
    'हेअरिंग',
  ];

  static const List<String> _todayStarts = <String>['आजच'];
  static const _tomorrowWords = {
    'उद्या',
    'उद्याची',
    'उद्याच्या',
    'उद्याचा',
    'उद्याचे',
    'उद्यासाठी',
    'उद्याच',
  };
  static const List<String> _weekStarts = <String>[
    'आठवड',
    'सप्ताह',
    'साप्ताहिक',
    'हफ्त',
  ];

  static const List<String> _pendingStems = <String>[
    'बाकी',
    'प्रलंबित',
    'लंबित',
    'पेंडिंग',
    'pending',
    'शेष',
    'अपूर्ण',
    'उर्वरित',
    'todo',
    'बाकीच',
    'outstanding',
  ];

  static const List<String> _queryStems = <String>[
    'दाखव',
    'बघ',
    'दिखा',
    'बता',
    'सांग',
    'किती',
    'पहा',
    'पाहिजे',
    'show',
    'list',
    'display',
    'view',
    'how',
    'total',
    'सर्व',
    'all',
  ];

  static const List<String> _createCues = <String>[
    'तयार',
    'जोड',
    'नोंद',
    'नोंदव',
    'बनव',
    'बना',
    'नवीन',
    'नवा',
    'नवी',
    'नया',
    'नई',
    'नयी',
  ];

  static const Set<String> _createExactCues = <String>{
    'add',
    'create',
    'new',
    'newtask',
  };

  static const List<String> _caseCues = <String>[
    'केस',
    'case',
    'प्रकरण',
    'मामला',
    'मामले',
    'मुकदम',
    'मुकद्दम',
    'नंबर',
    'क्रमांक',
    'नं',
  ];

  static const List<String> _explicitSearchStems = <String>[
    'शोध',
    'खोज',
    'ढूंढ',
    'ढूँढ',
    'find',
    'search',
    'lookup',
  ];

  static const List<String> _searchStems = <String>[
    ..._explicitSearchStems,
    'लाव',
    'बघ',
    'दाखव',
    'दिखा',
    'बता',
    'सांग',
    'show',
    'display',
    'view',
    'list',
    'माहिती',
    'तपशील',
    'info',
    'detail',
    'open',
    'उघड',
    'पहा',
  ];

  static const List<String> _paymentStrongNouns = <String>[
    'भुगतेन',
    'भुगतान',
    'पेमेंट',
    'पेमेन्ट',
    'बकाया',
    'थकबाकी',
    'outstanding',
    'payment',
    'payments',
    'dues',
    'arrears',
  ];

  static const List<String> _paymentWeakNouns = <String>[
    'पैस',
    'रक्कम',
    'शिल्लक',
    'फी',
    'fee',
    'fees',
  ];

  static const List<String> _paymentQueryStems = <String>[
    'किती',
    'सारांश',
    'summary',
    'दाखव',
    'दिखा',
    'सांग',
    'बता',
    'list',
    'show',
    'total',
    'एकूण',
    'amount',
    'बाकी',
    'outstanding',
  ];

  static const Set<String> _fillerWords = <String>{
    'कृपया',
    'साठी',
    'करिता',
    'चा',
    'ची',
    'चे',
    'च्या',
    'ला',
    'मध्ये',
    'माझा',
    'माझी',
    'माझे',
    'माझ्या',
    'माझ्यासाठी',
    'मेरा',
    'मेरी',
    'मेरे',
    'my',
    'the',
    'a',
    'an',
    'please',
    'for',
    'of',
    'about',
    'due',
    'एक',
    'हा',
    'ही',
    'हे',
    'that',
    'this',
    'यांच्या',
    'यांची',
    'त्यांच्या',
    'त्यांची',
  };

  static const List<String> _deletionStems = <String>[
    'delete',
    'remove',
    'erase',
    'discard',
    'destroy',
    'purge',
    'wipe',
    'trash',
    'drop',
    'डिलीट',
    'हटव',
    'हटा',
    'काढ',
    'नष्ट',
    'मिटव',
    'मिटा',
    'रद्द',
    'cancel',
  ];

  static const List<String> _financialActionStems = <String>[
    'pay',
    'paid',
    'refund',
    'withdraw',
    'debit',
    'credit',
    'भरा',
    'भर',
    'भरणे',
    'भरून',
    'जमा',
    'निकाल',
    'वसूल',
  ];

  static const Set<String> _financialActionExact = <String>{
    'pay',
    'paid',
    'refund',
    'withdraw',
    'debit',
    'credit',
    'भर',
    'जमा',
  };

  static const List<String> _ambiguousMoneyActions = <String>[
    'transfer',
    'send',
    'पाठव',
    'ट्रान्सफर',
    'भेज',
  ];

  static const Set<String> _affirmations = <String>{
    'होय',
    'हो',
    'हाँ',
    'हां',
    'yes',
    'y',
    'confirm',
    'पुष्टी',
    'स्वीकार',
    'स्वीकारतो',
    'स्वीकारते',
    'ठीक',
    'ठीक आहे',
    'ok',
    'okay',
    'correct',
    'बरं',
    'बरोबर',
    'approved',
    'approve',
    'निश्चित',
  };

  static const Set<String> _negations = <String>{
    'नाही',
    'ना',
    'नको',
    'नका',
    'नहीं',
    'मत',
    'no',
    'nope',
    'not',
    'never',
    'dont',
    'नहि',
    'नही',
    'cancel',
    'रद्द',
    'थांब',
    'थांबा',
    'stop',
    'reject',
    'deny',
  };

  static bool startsWithAny(List<String> tokens, List<String> stems) {
    for (final token in tokens) {
      for (final stem in stems) {
        if (token.startsWith(stem)) {
          return true;
        }
      }
    }
    return false;
  }

  static bool equalsAny(List<String> tokens, Set<String> values) =>
      tokens.any(values.contains);

  static bool containsPhrase(List<String> tokens, List<String> phrase) {
    if (phrase.isEmpty || phrase.length > tokens.length) {
      return false;
    }
    for (var i = 0; i <= tokens.length - phrase.length; i++) {
      var matched = true;
      for (var j = 0; j < phrase.length; j++) {
        if (tokens[i + j] != phrase[j]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        return true;
      }
    }
    return false;
  }

  static bool containsAnyPhrase(
    List<String> tokens,
    List<List<String>> phrases,
  ) => phrases.any((phrase) => containsPhrase(tokens, phrase));

  static bool isHearingToken(String token) =>
      _hearingStems.any(token.startsWith);

  static bool hasHearingCue(List<String> tokens) => tokens.any(isHearingToken);

  static bool isTaskNoun(String token) {
    if (token.startsWith('टास्क') ||
        token.startsWith('कार्य') ||
        token.startsWith('कर्तव्य') ||
        token == 'task' ||
        token == 'tasks') {
      return true;
    }
    // काम, कामे, कामं, कामांची, कामांना, कामाचे, कामासाठी — but not कामगार.
    return token == 'काम' ||
        token.startsWith('कामे') ||
        token.startsWith('कामं') ||
        token.startsWith('कामा') ||
        token.startsWith('कामां') ||
        token.startsWith('कामाच') ||
        token.startsWith('कामास');
  }

  static bool hasTaskNoun(List<String> tokens) => tokens.any(isTaskNoun);

  static bool hasPendingCue(List<String> tokens) =>
      tokens.any((token) => _pendingStems.any(token.startsWith)) ||
      tokens.any(
        (token) => token.startsWith('माझ') || token.startsWith('मेर'),
      ) ||
      tokens.contains('my') ||
      containsPhrase(tokens, const <String>['to', 'do']);

  static bool hasTaskQueryCue(List<String> tokens) =>
      hasPendingCue(tokens) ||
      tokens.any((token) => _queryStems.any(token.startsWith)) ||
      containsPhrase(tokens, const <String>['how', 'many']);

  static bool isCreateCueToken(String token) =>
      _createCues.any(token.startsWith) || _createExactCues.contains(token);

  static bool hasCreateCue(List<String> tokens) => tokens.any(isCreateCueToken);

  static bool isCaseCueToken(String token) => _caseCues.any(token.startsWith);

  static bool hasCaseCue(List<String> tokens) => tokens.any(isCaseCueToken);

  static bool isPendingCueToken(String token) =>
      _pendingStems.any(token.startsWith) ||
      token.startsWith('माझ') ||
      token.startsWith('मेर') ||
      token == 'my';

  static bool isQueryCueToken(String token) =>
      _queryStems.any(token.startsWith) || token == 'how';

  static bool isSearchToken(String token) => _searchStems.any(token.startsWith);

  static bool isExplicitSearchToken(String token) =>
      _explicitSearchStems.any(token.startsWith);

  static bool hasSearchCue(List<String> tokens) => tokens.any(isSearchToken);

  static bool hasExplicitSearchCue(List<String> tokens) =>
      tokens.any(isExplicitSearchToken);

  static bool isPaymentStrongNoun(String token) =>
      _paymentStrongNouns.any(token.startsWith);

  static bool isPaymentWeakNoun(String token) =>
      _paymentWeakNouns.any(token.startsWith);

  static bool hasPaymentNoun(List<String> tokens) => tokens.any(
    (token) => isPaymentStrongNoun(token) || isPaymentWeakNoun(token),
  );

  static bool hasPaymentStrongNoun(List<String> tokens) =>
      tokens.any(isPaymentStrongNoun);

  static bool hasPaymentQueryCue(List<String> tokens) =>
      tokens.any((token) => _paymentQueryStems.any(token.startsWith)) ||
      containsPhrase(tokens, const <String>['how', 'much']);

  static bool isFiller(String token) => _fillerWords.contains(token);

  static bool isDeletionToken(String token) =>
      _deletionStems.any(token.startsWith);

  static bool hasDeletionCue(List<String> tokens) =>
      tokens.any(isDeletionToken);

  static bool isFinancialActionToken(String token) {
    if (_financialActionExact.contains(token)) {
      return true;
    }
    // 'payment' must not be treated as the verb 'pay'.
    if (token.startsWith('payment') || token.startsWith('payments')) {
      return false;
    }
    return _financialActionStems.any(token.startsWith);
  }

  static bool hasFinancialActionCue(List<String> tokens) {
    if (tokens.any(isFinancialActionToken)) {
      return true;
    }

    const actionVerbs = <String>{
      'करा',
      'कर',
      'करून',
      'दे',
      'द्या',
      'देणे',
      'make',
      'record',
      'receive',
      'collect',
      'करो',
      'करें',
      'कीजिए',
      'दो',
      'do',
    };
    final hasPaymentNoun = tokens.any(
      (token) => isPaymentStrongNoun(token) || isPaymentWeakNoun(token),
    );
    if (hasPaymentNoun && tokens.any(actionVerbs.contains)) {
      return true;
    }

    final hasAmountContext =
        hasPaymentNoun ||
        tokens.any(
          (token) =>
              token == 'money' ||
              token == 'funds' ||
              token == 'amount' ||
              token == 'rupees' ||
              token == 'रुपये' ||
              token == 'रक्कम',
        ) ||
        tokens.any((token) => RegExp(r'^₹?\d+$').hasMatch(token));
    final hasAmbiguousAction = tokens.any(
      (token) => _ambiguousMoneyActions.any(token.startsWith),
    );
    return hasAmbiguousAction && hasAmountContext;
  }

  static bool isAffirmationToken(String token) => _affirmations.contains(token);

  static bool isNegationToken(String token) => _negations.contains(token);

  static bool hasNegation(List<String> tokens) => tokens.any(isNegationToken);

  static bool hasAffirmation(List<String> tokens) =>
      tokens.any(isAffirmationToken);

  static Set<TimeWindow> detectTimeWindows(List<String> tokens) {
    final windows = <TimeWindow>{};
    for (final token in tokens) {
      if (token == 'upcoming' || token == 'आगामी') {
        windows.add(TimeWindow.upcoming);
      }
      if (token == 'आज' ||
          token == 'today' ||
          token == 'todays' ||
          _todayStarts.any(token.startsWith)) {
        windows.add(TimeWindow.today);
      }
      if (_tomorrowWords.contains(token) ||
          token == 'tomorrow' ||
          token == 'tomorrows') {
        windows.add(TimeWindow.tomorrow);
      }
      if (token == 'week' ||
          token == 'weekly' ||
          _weekStarts.any(token.startsWith)) {
        windows.add(TimeWindow.thisWeek);
      }
    }
    return windows;
  }

  static bool isTimeWindowToken(String token) =>
      detectTimeWindows([token]).isNotEmpty;

  /// Words that should not become part of a task title or search phrase.
  static bool isCommandWord(String token) {
    if (isTaskNoun(token) ||
        isHearingToken(token) ||
        isTimeWindowToken(token) ||
        isSearchToken(token) ||
        isDeletionToken(token) ||
        isFinancialActionToken(token) ||
        hasCreateCue(<String>[token]) ||
        hasCaseCue(<String>[token]) ||
        hasPendingCue(<String>[token]) ||
        _paymentStrongNouns.any(token.startsWith) ||
        _paymentWeakNouns.any(token.startsWith) ||
        _paymentQueryStems.any(token.startsWith)) {
      return true;
    }
    return isFiller(token);
  }
}
