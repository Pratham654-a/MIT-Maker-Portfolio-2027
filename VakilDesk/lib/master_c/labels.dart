import 'package:material_ui/material_ui.dart';

import 'data/workspace_snapshot.dart';

/// UI captions only. Never translate identifiers, stored values or commands.
class PracticeLabels extends InheritedWidget {
  const PracticeLabels({
    super.key,
    required this.language,
    required super.child,
  });
  final String language;
  @override
  bool updateShouldNotify(PracticeLabels oldWidget) =>
      language != oldWidget.language;
  static const _captions = <String, (String, String)>{
    'Today': ('आज', 'आज'),
    'Cases': ('मामले', 'प्रकरणे'),
    'Assistant': ('सहायक', 'सहाय्यक'),
    'Calendar': ('कैलेंडर', 'दिनदर्शिका'),
    'More': ('और', 'अधिक'),
    'Clients': ('मुवक्किल', 'अशील'),
    'Client 360': ('मुवक्किल 360', 'अशील 360'),
    'Accounting': ('लेखा', 'लेखा'),
    'Documents': ('दस्तावेज़', 'कागदपत्रे'),
    'Active Cases': ('सक्रिय मामले', 'सक्रिय प्रकरणे'),
    'Hearings Today': ('आज की सुनवाई', 'आजच्या सुनावण्या'),
    'Pending Tasks': ('लंबित कार्य', 'प्रलंबित कामे'),
    'Outstanding Fees': ('बकाया फीस', 'बाकी शुल्क'),
    'Good morning': ('सुप्रभात', 'सुप्रभात'),
    'Good afternoon': ('नमस्कार', 'नमस्कार'),
    'Good evening': ('शुभ संध्या', 'शुभ संध्याकाळ'),
    'Advocate': ('अधिवक्ता', 'वकील'),
    'Here is your practice overview for today.': (
      'आज के काम का सारांश',
      'आजच्या कामाचा आढावा',
    ),
    'Ask VakilDesk': ('VakilDesk से पूछें', 'VakilDesk ला विचारा'),
    'Type a command': ('निर्देश लिखें', 'सूचना लिहा'),
    'Microphone input': ('बोलकर लिखें', 'बोलून लिहा'),
    'Review command': ('निर्देश जाँचें', 'सूचना तपासा'),
    'Hearing Calendar': ('सुनवाई कैलेंडर', 'सुनावणी दिनदर्शिका'),
    'Month': ('महीना', 'महिना'),
    'Week': ('सप्ताह', 'आठवडा'),
    'Day': ('दिन', 'दिवस'),
    'Case board': ('मामलों की सूची', 'प्रकरणांची यादी'),
    'Overview': ('सारांश', 'आढावा'),
    'Hearings': ('सुनवाई', 'सुनावण्या'),
    'Fees': ('फीस', 'शुल्क'),
    'Tasks': ('कार्य', 'कामे'),
    'Next Hearing': ('अगली सुनवाई', 'पुढील सुनावणी'),
    'Document Vault': ('दस्तावेज़ संग्रह', 'कागदपत्र संग्रह'),
    'Import Document': ('दस्तावेज़ जोड़ें', 'कागदपत्र जोडा'),
    'Diary Migration': ('डायरी आयात', 'डायरी आयात'),
    'Take photo': ('फ़ोटो लें', 'फोटो काढा'),
    'Choose from gallery': ('गैलरी से चुनें', 'गॅलरीतून निवडा'),
    'Settings': ('सेटिंग्स', 'सेटिंग्ज'),
    'Save settings': ('सेटिंग्स सहेजें', 'सेटिंग्ज जतन करा'),
    'Refresh': ('फिर लोड करें', 'पुन्हा लोड करा'),
    'Cancel': ('रद्द करें', 'रद्द करा'),
    'Record Payment': ('भुगतान दर्ज करें', 'भरणा नोंदवा'),
    'Confirm payment': ('भुगतान की पुष्टि करें', 'भरण्याची पुष्टी करा'),
    'Enter a valid positive amount': (
      'शून्य से अधिक राशि दर्ज करें',
      'शून्यापेक्षा जास्त रक्कम भरा',
    ),
    'Payment exceeds outstanding balance': (
      'राशि बकाया से अधिक है',
      'रक्कम बाकीपेक्षा जास्त आहे',
    ),
    'Approve': ('स्वीकार करें', 'मंजूर करा'),
    'Reject': ('अस्वीकार करें', 'नाकारा'),
    'Defer': ('स्थगित करें', 'पुढे ढकला'),
    'Decision history': ('निर्णय इतिहास', 'निर्णयांचा इतिहास'),
    'Review source': ('स्रोत जाँचें', 'स्रोत तपासा'),
    'Review & Approve': ('जाँचें और स्वीकृत करें', 'तपासा व मंजूर करा'),
    'File unavailable. Check the original and import another copy if needed.': (
      'फ़ाइल उपलब्ध नहीं है। मूल फ़ाइल जाँचें।',
      'फाइल उपलब्ध नाही. मूळ फाइल तपासा.',
    ),
    "EVALUATION BUILD - synthetic data only": (
      "मूल्यांकन संस्करण • केवल काल्पनिक डेटा",
      "मूल्यमापन आवृत्ती • फक्त काल्पनिक माहिती",
    ),
    "Legal Practice Operating System": (
      "विधि व्यवसाय प्रबंधन प्रणाली",
      "वकिली व्यवसाय व्यवस्थापन प्रणाली",
    ),
    "Practice at a glance": ("काम का सारांश", "कामाचा आढावा"),
    "Today's Hearings": ("आज की सुनवाइयाँ", "आजच्या सुनावण्या"),
    "View All": ("सभी देखें", "सर्व पाहा"),
    "total records": ("कुल रिकॉर्ड", "एकूण नोंदी"),
    "tomorrow": ("कल की सुनवाइयाँ", "उद्याच्या सुनावण्या"),
    "No overdue tasks": ("कोई कार्य अतिदेय नहीं", "मुदत उलटलेले काम नाही"),
    "overdue": ("अतिदेय", "मुदत उलटलेली"),
    "collected": ("प्राप्त", "जमा"),
    "No fees recorded": ("फीस दर्ज नहीं", "शुल्क नोंदवलेले नाही"),
    "Find cases, check hearings, create tasks and more.": (
      "मामले खोजें, सुनवाई देखें और कार्य बनाएँ।",
      "प्रकरणे शोधा, सुनावण्या पाहा आणि कामे नोंदवा.",
    ),
    "No hearings recorded today.": (
      "आज कोई सुनवाई दर्ज नहीं है।",
      "आज सुनावणीची नोंद नाही.",
    ),
    "No upcoming hearing dates are recorded in the local workspace.": (
      "आगामी सुनवाई की तारीख दर्ज नहीं है।",
      "पुढील सुनावणीची तारीख नोंदवलेली नाही.",
    ),
    "Diary": ("डायरी", "दैनंदिनी"),
    "Time not specified": ("समय निर्दिष्ट नहीं है", "वेळ नमूद केलेली नाही"),
    "Local record": ("स्थानीय रिकॉर्ड", "स्थानिक नोंद"),
    "Simulated judicial source": (
      "काल्पनिक न्यायिक स्रोत",
      "काल्पनिक न्यायालयीन स्रोत",
    ),
    "Simulated source": ("काल्पनिक स्रोत", "काल्पनिक स्रोत"),
    "Unavailable": ("उपलब्ध नहीं", "उपलब्ध नाही"),
    "Judicial Digital Twin": (
      "न्यायिक डिजिटल प्रतिरूप",
      "न्यायालयीन डिजिटल प्रतिरूप",
    ),
    "Discrepancy detected": ("विसंगति मिली", "तफावत आढळली"),
    "Human review required": ("मानवीय समीक्षा आवश्यक", "मानवी पडताळणी आवश्यक"),
    "Refresh simulated source": (
      "काल्पनिक स्रोत फिर जाँचें",
      "काल्पनिक स्रोत पुन्हा तपासा",
    ),
    "Review decision": ("निर्णय की समीक्षा", "निर्णयाचा आढावा"),
    "Decision reason": ("निर्णय का कारण", "निर्णयाचे कारण"),
    "Give a reason": ("कारण लिखें", "कारण लिहा"),
    "Record decision": ("निर्णय दर्ज करें", "निर्णय नोंदवा"),
    "Approved": ("स्वीकृत", "मंजूर"),
    "Rejected": ("अस्वीकृत", "नाकारले"),
    "Deferred": ("स्थगित", "पुढे ढकलले"),
    "Technical details": ("तकनीकी विवरण", "तांत्रिक तपशील"),
    "No decisions recorded.": (
      "कोई निर्णय दर्ज नहीं है।",
      "निर्णय नोंदवलेला नाही.",
    ),
    "Retrieved": ("प्राप्ति", "प्राप्ती"),
    "Refresh due": ("अगली जाँच", "पुढील तपासणी"),
    "Reviewed": ("समीक्षा", "पडताळणी"),
    "Next hearing": ("अगली सुनवाई", "पुढील सुनावणी"),
    "Case number": ("मामला संख्या", "प्रकरण क्रमांक"),
    "Court": ("न्यायालय", "न्यायालय"),
    "Client": ("मुवक्किल", "अशील"),
    "Status": ("स्थिति", "स्थिती"),
    "Case Information": ("मामले की जानकारी", "प्रकरणाची माहिती"),
    "View Details": ("विवरण देखें", "तपशील पाहा"),
    "Hearing purpose": ("सुनवाई का उद्देश्य", "सुनावणीचा उद्देश"),
    "Courtroom": ("न्याय कक्ष", "न्यायालय कक्ष"),
    "Missing": ("दर्ज नहीं", "नोंद नाही"),
    "Pending": ("लंबित", "प्रलंबित"),
    "Active": ("सक्रिय", "सक्रिय"),
    "Disposed": ("निपटाया गया", "निकाली"),
    "Archived": ("संग्रहीत", "संग्रहित"),
    "All": ("सभी", "सर्व"),
    "Recent": ("हाल के", "अलीकडील"),
    "Hearing date": ("सुनवाई की तारीख", "सुनावणीची तारीख"),
    "Search case number, client or court": (
      "मामला संख्या, मुवक्किल या न्यायालय खोजें",
      "प्रकरण क्रमांक, अशील किंवा न्यायालय शोधा",
    ),
    "Add Case": ("मामला जोड़ें", "प्रकरण जोडा"),
    "Sort": ("क्रम", "क्रम"),
    "Mon": ("सोम", "सोम"),
    "Tue": ("मंगल", "मंगळ"),
    "Wed": ("बुध", "बुध"),
    "Thu": ("गुरु", "गुरु"),
    "Fri": ("शुक्र", "शुक्र"),
    "Sat": ("शनि", "शनि"),
    "Sun": ("रवि", "रवि"),
    "Case": ("मामला", "प्रकरण"),
    "Hearing": ("सुनवाई", "सुनावणी"),
    "recorded": ("दर्ज", "नोंदी"),
    "active · local records only": (
      "सक्रिय • केवल स्थानीय रिकॉर्ड",
      "सक्रिय • फक्त स्थानिक नोंदी",
    ),
    "Due": ("बकाया", "बाकी"),
    "No matching cases": ("कोई मामला नहीं मिला", "जुळणारे प्रकरण नाही"),
    "No cases yet": ("अभी कोई मामला नहीं", "अजून प्रकरणे नाहीत"),
    "Clear search": ("खोज हटाएँ", "शोध साफ करा"),
    "No hearing date": ("तारीख दर्ज नहीं", "तारीख नोंदवलेली नाही"),
    "No date recorded": ("तारीख दर्ज नहीं", "तारीख नोंदवलेली नाही"),
    "Dates match": ("तारीखें समान हैं", "तारखा जुळतात"),
    "Check source": ("स्रोत जाँचें", "स्रोत तपासा"),
    "Free": ("खाली", "रिकामे"),
    "No listed hearings": ("सुनवाई सूचीबद्ध नहीं", "सुनावणीची नोंद नाही"),
    "No hearings on this date": (
      "इस तारीख पर कोई सुनवाई नहीं",
      "या तारखेला सुनावणी नाही",
    ),
    "Use the arrows or Today to browse another date. New hearings appear from case hearing dates and diary entries.":
        (
          "तीर या आज से तारीख चुनें। सुनवाई मामले और डायरी की तारीखों से दिखती है।",
          "बाण किंवा आज वापरून तारीख निवडा. सुनावण्या प्रकरणे व दैनंदिनीतील तारखांवरून दिसतात.",
        ),
    "Potential same-day conflict": (
      "एक ही दिन सुनवाई की संभावना जाँचें",
      "एकाच दिवशी सुनावण्या असल्यास वेळा तपासा",
    ),
    "Filter hearings": ("सुनवाई छाँटें", "सुनावण्या गाळा"),
    "Next period": ("अगली अवधि", "पुढील कालावधी"),
    "Previous period": ("पिछली अवधि", "मागील कालावधी"),
    "All hearings": ("सभी सुनवाइयाँ", "सर्व सुनावण्या"),
    "Cases only": ("केवल मामले", "फक्त प्रकरणे"),
    "Diary only": ("केवल डायरी", "फक्त दैनंदिनी"),
    "hearing recorded": ("सुनवाई दर्ज", "सुनावणी नोंदवली"),
    "hearings recorded": ("सुनवाइयाँ दर्ज", "सुनावण्या नोंदवल्या"),
    "Add hearing": ("सुनवाई जोड़ें", "सुनावणी जोडा"),
    "Hearings come from stored case dates and diary entries. Local records do not contain hearing times or live court listings.":
        (
          "मामलों और डायरी की दर्ज तारीखें दिखाई गई हैं। समय और न्यायालय की लाइव सूची उपलब्ध नहीं हैं।",
          "प्रकरणे व दैनंदिनीतील नोंदवलेल्या तारखा दाखवल्या आहेत. वेळा आणि थेट न्यायालयीन सूची उपलब्ध नाहीत.",
        ),
    "Approve hearing change?": (
      "सुनवाई का बदलाव स्वीकार करें?",
      "सुनावणीचा बदल मंजूर करायचा?",
    ),
    "Reject hearing change?": (
      "सुनवाई का बदलाव अस्वीकार करें?",
      "सुनावणीचा बदल नाकारायचा?",
    ),
    "Defer hearing change?": ("निर्णय स्थगित करें?", "निर्णय पुढे ढकलायचा?"),
    "Only the local hearing date will change. Check reminders afterwards.": (
      "केवल स्थानीय सुनवाई की तारीख बदलेगी। बाद में अनुस्मारक जाँचें।",
      "फक्त स्थानिक सुनावणीची तारीख बदलेल. नंतर स्मरणपत्रे तपासा.",
    ),
    "Keep the local date and close this proposal.": (
      "स्थानीय तारीख रखें और प्रस्ताव बंद करें।",
      "स्थानिक तारीख कायम ठेवून प्रस्ताव बंद करा.",
    ),
    "Keep the local date and review again later.": (
      "स्थानीय तारीख रखें और बाद में समीक्षा करें।",
      "स्थानिक तारीख कायम ठेवा आणि नंतर तपासा.",
    ),
    "Potential same-day conflict with": (
      "इस दिन अन्य सुनवाई संभव है",
      "या दिवशी इतर सुनावणी शक्य आहे",
    ),
    "Check times manually.": ("समय स्वयं जाँचें।", "वेळा स्वतः तपासा."),
    "Schedule change. Check clashes before deciding.": (
      "तारीख बदली है। निर्णय से पहले अन्य सुनवाई जाँचें।",
      "तारीख बदलली आहे. निर्णयापूर्वी इतर सुनावण्या तपासा.",
    ),
    "Review manually. Local value retained.": (
      "स्वयं जाँचें। स्थानीय जानकारी रखी गई है।",
      "स्वतः तपासा. स्थानिक नोंद कायम आहे.",
    ),
    "Field review": ("जानकारी की जाँच", "तपशील तपासा"),
    "Source snapshots": ("स्रोत की प्रतियाँ", "स्रोताच्या प्रती"),
    "No hearing change to apply.": (
      "तारीख में कोई बदलाव नहीं।",
      "तारखेत बदल नाही.",
    ),
    "This snapshot already has a final decision.": (
      "इस प्रति पर अंतिम निर्णय हो चुका है।",
      "या प्रतीवर अंतिम निर्णय झाला आहे.",
    ),
    "Unavailable or stale evidence. Refresh before review.": (
      "जानकारी अनुपलब्ध या पुरानी है। फिर जाँचें।",
      "माहिती उपलब्ध नाही किंवा जुनी आहे. पुन्हा तपासा.",
    ),
    "Fresh retrieval": ("नई जानकारी प्राप्त", "नवीन माहिती मिळाली"),
    "Judicial data retrieved. Human verification required.": (
      "न्यायिक जानकारी प्राप्त हुई। मानवीय जाँच आवश्यक है।",
      "न्यायालयीन माहिती मिळाली. मानवी पडताळणी आवश्यक आहे.",
    ),
    "Source observed": ("स्रोत का अवलोकन", "स्रोत तपासला"),
    "Workflow simulation lab": (
      "कार्यप्रवाह सिमुलेशन प्रयोगशाला",
      "कार्यप्रवाह अनुकरण प्रयोगशाळा",
    ),
    "SIMULATED RESEARCH ENVIRONMENT": (
      "काल्पनिक शोध वातावरण",
      "काल्पनिक संशोधन वातावरण",
    ),
    "How often should a case be checked?": (
      "मामले की जाँच कितनी बार हो?",
      "प्रकरण किती वेळा तपासावे?",
    ),
    "Compare four policies on the same fictional schedule. No case records or live credits are used.":
        (
          "एक ही काल्पनिक समय-सारणी पर चार नीतियाँ जाँचें। असली रिकॉर्ड या क्रेडिट का उपयोग नहीं होता।",
          "एकाच काल्पनिक वेळापत्रकावर चार धोरणे तपासा. प्रत्यक्ष नोंदी किंवा क्रेडिट वापरले जात नाहीत.",
        ),
    "Scenario": ("परिदृश्य", "परिस्थिती"),
    "Any change clears previous results.": (
      "बदलाव करने पर पुराने परिणाम हटेंगे।",
      "बदल केल्यावर जुने निकाल हटतील.",
    ),
    "Routine workload": ("सामान्य कार्यभार", "नियमित काम"),
    "Hearing-intensive": ("अधिक सुनवाइयाँ", "जास्त सुनावण्या"),
    "Restricted budget": ("सीमित बजट", "मर्यादित खर्च"),
    "High source failure": ("बार-बार स्रोत विफल", "वारंवार स्रोत अपयशी"),
    "Advanced parameters": ("विस्तृत सेटिंग्स", "तपशीलवार पर्याय"),
    "Custom": ("अपना चयन", "स्वतःची निवड"),
    "cases": ("मामले", "प्रकरणे"),
    "days": ("दिन", "दिवस"),
    "Seed": ("सीड", "सीड"),
    "credits/day": ("क्रेडिट प्रति दिन", "क्रेडिट प्रतिदिन"),
    "Compare policies": ("नीतियों की तुलना करें", "धोरणांची तुलना करा"),
    "Simulated days": ("काल्पनिक दिन", "काल्पनिक दिवस"),
    "Hearing interval in days": (
      "सुनवाइयों का अंतर (दिन)",
      "सुनावणीतील अंतर (दिवस)",
    ),
    "Postponement assumption (%)": ("स्थगन अनुमान (%)", "तहकुबीचा अंदाज (%)"),
    "Request failure assumption (%)": (
      "अनुरोध विफलता अनुमान (%)",
      "विनंती अपयशाचा अंदाज (%)",
    ),
    "Daily credits A": ("दैनिक क्रेडिट A", "दैनिक क्रेडिट A"),
    "Daily credits B": ("दैनिक क्रेडिट B", "दैनिक क्रेडिट B"),
    "Results": ("परिणाम", "निकाल"),
    "Fresh means fewer than five days since the last observation.": (
      "पिछली जाँच से पाँच दिन से कम का समय ताज़ा माना गया है।",
      "शेवटच्या तपासणीपासून पाच दिवसांपेक्षा कमी कालावधी ताजा मानला आहे.",
    ),
    "Fixed interval": ("निश्चित अंतराल", "ठराविक अंतर"),
    "Hearing proximity": ("सुनवाई की निकटता", "सुनावणीची जवळीक"),
    "Adaptive": ("अनुकूली", "अनुकूल"),
    "Failure-aware adaptive": ("विफलता आधारित अनुकूली", "अपयशानुसार अनुकूल"),
    "Fictional schedule": ("काल्पनिक कार्यक्रम", "काल्पनिक वेळापत्रक"),
    "fresh case-days": ("अद्यतन मामला-दिन", "अद्ययावत प्रकरण-दिवस"),
    "successful": ("सफल", "यशस्वी"),
    "failed": ("विफल", "अयशस्वी"),
    "credits": ("क्रेडिट", "क्रेडिट"),
    "Metric details · A / B": ("माप विवरण · A / B", "मापन तपशील · A / B"),
    "Calendar and model assumptions": (
      "कैलेंडर और मान्यताएँ",
      "दिनदर्शिका आणि गृहीतके",
    ),
    "Financial Overview": ("वित्तीय सारांश", "आर्थिक आढावा"),
    "Total Fees": ("कुल फीस", "एकूण शुल्क"),
    "Total Received": ("कुल प्राप्त", "एकूण जमा"),
    "Total Outstanding": ("कुल बकाया", "एकूण बाकी"),
    "Total Overpayments": ("कुल अतिरिक्त भुगतान", "एकूण अतिरिक्त भरणा"),
    "Net Balance": ("शुद्ध शेष", "निव्वळ शिल्लक"),
    "Collection Rate": ("वसूली दर", "वसुलीचे प्रमाण"),
    "Received / billed": ("प्राप्त / बिल", "जमा / देय"),
    "Settled": ("पूरा भुगतान", "पूर्ण भरणा"),
    "Partial": ("आंशिक", "अंशतः"),
    "Unpaid": ("भुगतान शेष", "अदा केलेले नाही"),
    "Add Fee": ("फीस जोड़ें", "शुल्क जोडा"),
    "No matching fee records": (
      "फीस का रिकॉर्ड नहीं मिला",
      "शुल्काची नोंद सापडली नाही",
    ),
    "Total Fee": ("कुल फीस", "एकूण शुल्क"),
    "Received": ("प्राप्त", "जमा"),
    "Outstanding": ("बकाया", "बाकी"),
    "Total billed": ("कुल बिल", "एकूण बिल"),
    "No dues": ("बकाया नहीं", "बाकी नाही"),
    "Client balance due": ("मुवक्किल का बकाया", "अशिलाकडून येणे"),
    "Overpayments": ("अतिरिक्त भुगतान", "अतिरिक्त भरणा"),
    "Payment History": ("भुगतान इतिहास", "भरण्याचा इतिहास"),
    "No payments recorded yet": (
      "अभी भुगतान दर्ज नहीं है",
      "अजून भरणा नोंदवलेला नाही",
    ),
    "Search file, client or case": (
      "फ़ाइल, मुवक्किल या मामला खोजें",
      "फाइल, अशील किंवा प्रकरण शोधा",
    ),
    "All Categories": ("सभी श्रेणियाँ", "सर्व श्रेणी"),
    "Recent documents": ("हाल के दस्तावेज़", "अलीकडील कागदपत्रे"),
    "Search results": ("खोज परिणाम", "शोध निकाल"),
    "Attached": ("संलग्न किया", "जोडले"),
    "Category": ("श्रेणी", "श्रेणी"),
    "Close": ("बंद करें", "बंद करा"),
    "file": ("फ़ाइल", "फाइल"),
    "files": ("फ़ाइलें", "फाइल"),
    "newest first": ("नई पहले", "नवीन आधी"),
    "No documents yet": ("अभी कोई दस्तावेज़ नहीं", "अजून कागदपत्रे नाहीत"),
    "No matching documents found": (
      "कोई दस्तावेज़ नहीं मिला",
      "जुळणारे कागदपत्र नाही",
    ),
    "Unable to load documents.": (
      "दस्तावेज़ नहीं खुल सके।",
      "कागदपत्रे उघडता आली नाहीत.",
    ),
    "Try another category or search term.": (
      "अन्य श्रेणी या शब्द आज़माएँ।",
      "दुसरी श्रेणी किंवा शब्द वापरा.",
    ),
    "Import a PDF or photo to start your vault.": (
      "PDF या फ़ोटो जोड़ें।",
      "PDF किंवा फोटो जोडा.",
    ),
    "Search local records or draft a task. You confirm before anything is saved.":
        (
          "स्थानीय रिकॉर्ड खोजें या कार्य का मसौदा बनाएँ। सहेजने से पहले पुष्टि करें।",
          "स्थानिक नोंदी शोधा किंवा कामाचा मसुदा तयार करा. जतन करण्यापूर्वी पुष्टी करा.",
        ),
    "Offline · no generative AI · no legal advice": (
      "ऑफ़लाइन • जनरेटिव AI और कानूनी सलाह नहीं",
      "ऑफलाइन • जनरेटिव्ह AI व कायदेशीर सल्ला नाही",
    ),
    "Reviewing…": ("जाँच जारी है…", "तपासणी सुरू आहे…"),
    "Open microphone assistant": (
      "माइक्रोफ़ोन सहायक खोलें",
      "मायक्रोफोन सहाय्यक उघडा",
    ),
    "For example: /hearing today": (
      "उदाहरण /hearing today",
      "उदाहरण /hearing today",
    ),
    "Clear command": ("निर्देश हटाएँ", "सूचना मिटवा"),
    "Choose a command to edit": (
      "संपादन के लिए निर्देश चुनें",
      "बदल करण्यासाठी सूचना निवडा",
    ),
    "Awaiting confirmation": ("पुष्टि की प्रतीक्षा", "पुष्टीची प्रतीक्षा"),
    "Review task": ("कार्य जाँचें", "काम तपासा"),
    "Task title": ("कार्य का शीर्षक", "कामाचे नाव"),
    "Due date": ("अंतिम तारीख", "अंतिम तारीख"),
    "No due date": ("अंतिम तारीख नहीं", "अंतिम तारीख नाही"),
    "Create task": ("कार्य बनाएँ", "काम नोंदवा"),
    "Confirm by": ("पुष्टि की समय सीमा", "पुष्टीची अंतिम वेळ"),
    "local time. Only the button below creates this task.": (
      "स्थानीय समय। केवल नीचे का बटन कार्य बनाता है।",
      "स्थानिक वेळ. फक्त खालील बटणाने काम नोंदवले जाईल.",
    ),
    "Task cancelled.": ("कार्य रद्द किया।", "काम रद्द केले."),
    "Task created.": ("कार्य बनाया गया।", "काम नोंदवले."),
    "Listening…": ("सुन रहे हैं…", "ऐकत आहे…"),
    "Start listening": ("सुनना शुरू करें", "ऐकणे सुरू करा"),
    "Stop listening": ("सुनना बंद करें", "ऐकणे थांबवा"),
    "Allow microphone": (
      "माइक्रोफ़ोन की अनुमति दें",
      "मायक्रोफोनला परवानगी द्या",
    ),
    "Microphone access is needed for speech. You can always type instead.": (
      "बोलने के लिए माइक्रोफ़ोन की अनुमति चाहिए। आप लिख भी सकते हैं।",
      "बोलण्यासाठी मायक्रोफोनची परवानगी लागते. तुम्ही टाइप करू शकता.",
    ),
    "Select a page or type entries": (
      "पृष्ठ चुनें या प्रविष्टियाँ लिखें",
      "पान निवडा किंवा नोंदी टाइप करा",
    ),
    "Prepare and check text": (
      "पाठ तैयार करें और जाँचें",
      "मजकूर तयार करा आणि तपासा",
    ),
    "Review entries and duplicates": (
      "प्रविष्टियाँ और दोहराव जाँचें",
      "नोंदी आणि पुनरावृत्ती तपासा",
    ),
    "Importing approved entries": (
      "स्वीकृत प्रविष्टियों का आयात",
      "मंजूर नोंदी आयात होत आहेत",
    ),
    "Private by design": ("स्थानीय प्रक्रिया", "स्थानिक प्रक्रिया"),
    "OCR runs on this device. Review every field; nothing is imported until you approve it.":
        (
          "OCR इसी डिवाइस पर चलता है। हर फ़ील्ड जाँचें। आपकी अनुमति के बाद ही आयात होगा।",
          "OCR याच उपकरणावर चालते. प्रत्येक रकाना तपासा. तुमच्या मंजुरीनंतरच आयात होईल.",
        ),
    "Printed text is supported. Handwriting recognition is not guaranteed.": (
      "मुद्रित पाठ समर्थित है। हस्तलेख पहचान की गारंटी नहीं है।",
      "छापील मजकूर समर्थित आहे. हस्ताक्षर ओळखण्याची हमी नाही.",
    ),
    "1. Import a diary image": (
      "1. डायरी की तस्वीर जोड़ें",
      "1. दैनंदिनीचा फोटो जोडा",
    ),
    "2. Recognize and review text": (
      "2. पाठ पहचानें और जाँचें",
      "2. मजकूर ओळखा आणि तपासा",
    ),
    "Recognized text (editable; manual transcription supported)": (
      "पहचाना गया पाठ (संपादित या स्वयं लिखें)",
      "ओळखलेला मजकूर (संपादन करा किंवा स्वतः लिहा)",
    ),
    "linked case": ("संबद्ध मामला", "जोडलेले प्रकरण"),
    "linked cases": ("संबद्ध मामले", "जोडलेली प्रकरणे"),
    "fee record": ("फीस रिकॉर्ड", "शुल्क नोंद"),
    "fee records": ("फीस रिकॉर्ड", "शुल्क नोंदी"),
    "Diary entry": ("डायरी प्रविष्टि", "दैनंदिनी नोंद"),
    "postponements": ("स्थगन", "तहकुबी"),
    "potential schedule clashes": (
      "संभावित समय-सारणी टकराव",
      "संभाव्य वेळापत्रक संघर्ष",
    ),
    "The seed fixes the schedule and source events. Each request uses one credit.":
        (
          "सीड समय-सारणी और स्रोत की घटनाएँ तय करता है। हर अनुरोध का एक क्रेडिट लगता है।",
          "सीड वेळापत्रक आणि स्रोताच्या घटना ठरवतो. प्रत्येक विनंतीला एक क्रेडिट लागते.",
        ),
    "Provider outage on day 5": (
      "पाँचवें दिन सेवा बंद",
      "पाचव्या दिवशी सेवा बंद",
    ),
    "Conflicting replies on 5% of otherwise successful draws": (
      "सफल अनुरोधों में 5% विरोधी जवाब",
      "यशस्वी विनंत्यांपैकी 5% परस्परविरोधी उत्तरे",
    ),
  };
  static String? languageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PracticeLabels>()?.language;

  static String month(BuildContext context, DateTime day) {
    final names = switch (languageOf(context)) {
      'hi' => 'जनवरी फ़रवरी मार्च अप्रैल मई जून जुलाई अगस्त सितंबर अक्टूबर नवंबर दिसंबर',
      'mr' => 'जानेवारी फेब्रुवारी मार्च एप्रिल मे जून जुलै ऑगस्ट सप्टेंबर ऑक्टोबर नोव्हेंबर डिसेंबर',
      _ => 'January February March April May June July August September October November December',
    };
    return names.split(' ')[day.month - 1];
  }

  static String date(BuildContext context, DateTime day, {bool long = false}) {
    final weekdays = switch (languageOf(context)) {
      'hi' => 'सोमवार मंगलवार बुधवार गुरुवार शुक्रवार शनिवार रविवार',
      'mr' => 'सोमवार मंगळवार बुधवार गुरुवार शुक्रवार शनिवार रविवार',
      _ => null,
    };
    if (weekdays == null) {
      return long ? formatLongDate(day) : formatShortDate(day);
    }
    final prefix = long ? '${weekdays.split(' ')[day.weekday - 1]}, ' : '';
    return '$prefix${day.day} ${month(context, day)} ${day.year}';
  }

  /// Only offset-bearing instants have a known conversion to India time.
  static String timestamp(BuildContext context, Object? raw) {
    final value = raw?.toString().trim() ?? '';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return of(context, 'Unavailable');
    if (!value.contains(RegExp(r'[T ]\d{2}:'))) return date(context, parsed);
    final t = parsed.isUtc
        ? parsed.add(const Duration(hours: 5, minutes: 30))
        : parsed;
    final minute = t.minute.toString().padLeft(2, '0');
    final clock = switch (languageOf(context)) {
      'hi' || 'mr' => '${t.hour.toString().padLeft(2, '0')}:$minute',
      _ =>
        '${t.hour % 12 == 0 ? 12 : t.hour % 12}:$minute ${t.hour < 12 ? 'AM' : 'PM'}',
    };
    return '${date(context, t)} · $clock${parsed.isUtc ? ' IST' : ''}';
  }

  static String of(BuildContext context, String caption) {
    final lang = languageOf(context);
    final pair = _captions[caption];
    return pair == null
        ? caption
        : switch (lang) {
            'hi' => pair.$1,
            'mr' => pair.$2,
            _ => caption,
          };
  }
}
