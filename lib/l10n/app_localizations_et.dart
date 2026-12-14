// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Estonian (`et`).
class AppLocalizationsEt extends AppLocalizations {
  AppLocalizationsEt([String locale = 'et']) : super(locale);

  @override
  String get languageEstonian => 'Eesti keel';

  @override
  String get languageEnglish => 'Inglise keel';

  @override
  String get guide => 'Juhend';

  @override
  String get about => 'Teave';

  @override
  String get theme => 'Teema';

  @override
  String get themeSystem => 'Seadme järgi';

  @override
  String get themeLight => 'Hele';

  @override
  String get themeDark => 'Tume';

  @override
  String get ttsSettings => 'Kõnesünteesi seaded';

  @override
  String get linkFailed => 'Linki ei õnnestunud avada.';

  @override
  String get voice => 'Hääl';

  @override
  String get system => 'Süsteemi hääl';

  @override
  String systemEngine(String engine) {
    return 'Kõnesünteesi mootor: $engine';
  }

  @override
  String get systemDevice => 'Seadme vaikimisi hääl';

  @override
  String get chooseVoice => 'Vali hääl';

  @override
  String get close => 'Sulge';

  @override
  String get preview => 'Kuula näidist';

  @override
  String get stopPreview => 'Peata näidis';

  @override
  String get previewHint => 'Kuulamisnupp mängib lühikese näidise.';

  @override
  String get tempo => 'Tempo';

  @override
  String get resetTempo => 'Lähtesta tempo';

  @override
  String get systemTempo => 'Süsteemi hääle tempot muudad telefoni seadetes.';

  @override
  String get open => 'Ava';

  @override
  String get hint => 'Kirjuta siia…';

  @override
  String get paste => 'Kleebi';

  @override
  String get copyText => 'Kopeeri tekst';

  @override
  String get clearText => 'Kustuta tekst';

  @override
  String get copied => 'Tekst kopeeritud';

  @override
  String characters(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n tähemärki',
      one: '1 tähemärk',
    );
    return '$_temp0';
  }

  @override
  String get speak => 'Räägi';

  @override
  String get stop => 'Peata';

  @override
  String get synthesizing => 'Sünteesin…';

  @override
  String get retry => 'Proovi uuesti';

  @override
  String get openSettings => 'Ava seaded';

  @override
  String get errNothing => 'Tekstis pole midagi ette lugeda.';

  @override
  String get errModel =>
      'Hääle laadimine ebaõnnestus. Paigalda rakendus uuesti.';

  @override
  String get errMemory =>
      'Mälu jäi väheks. Sulge mõni rakendus ja proovi uuesti.';

  @override
  String get errAudio => 'Heli ei saa praegu esitada.';

  @override
  String get errStorage => 'Seadme salvestusruum on täis.';

  @override
  String get errNoEstonian => 'Kõnesünteesi mootoril pole eesti häält.';

  @override
  String get errDataMissing => 'Eesti hääle andmed on alla laadimata.';

  @override
  String get errNetwork => 'Kõnesünteesi mootor vajab internetti.';

  @override
  String get errNotResponding => 'Kõnesünteesi mootor ei vasta.';

  @override
  String errOther(String code) {
    return 'Süntees ebaõnnestus (kood $code).';
  }

  @override
  String statusOurs(String voice) {
    return 'Seade kasutab Neurokõne ($voice) sünteesi';
  }

  @override
  String statusOther(String engine) {
    return 'Seade kasutab „$engine“ sünteesi';
  }

  @override
  String get statusApple => 'Neurokõne hääled on ka süsteemis';

  @override
  String get setUp => 'Seadista';

  @override
  String get hide => 'Peida';

  @override
  String get engineTitle => 'Neurokõne hääl';

  @override
  String get engineIntro =>
      'Seda häält kasutavad TalkBack ja rakendused, mis ise häält ei vali.';

  @override
  String engineSaved(String voice) {
    return '$voice seatud vaikimisi hääleks';
  }

  @override
  String get done => 'Valmis';

  @override
  String guideProgress(int done, int total) {
    return '$done / $total tehtud';
  }

  @override
  String get showPicture => 'Näita pilti';

  @override
  String get hidePicture => 'Peida pilt';

  @override
  String get stepDone => 'tehtud';

  @override
  String get guideOpenTitle => 'Ava telefoni kõnesünteesi seaded';

  @override
  String get guideOpenText =>
      'Seaded → Süsteem → Keeled → Kõnesünteesi väljund';

  @override
  String get guideEngineTitle => 'Vali eelistatud mootoriks TartuNLP Neurokõne';

  @override
  String get guideEngineText =>
      'Puuduta „Eelistatud kõnesünteesi mootor“ ja vali TartuNLP Neurokõne.';

  @override
  String get guideEngineDone => 'Rakendus märkas valikut ise.';

  @override
  String get guideVoiceTitle => 'Vali vaikimisi hääl';

  @override
  String get guideVoiceText =>
      'Seda häält kasutavad TalkBack ja teised rakendused.';

  @override
  String get listen => 'Kuula';

  @override
  String get guideTryTitle => 'Proovi järele';

  @override
  String get guideTryText =>
      'Lülita sisse TalkBack või „Vali ja kuula“ ja kuula telefoni.';

  @override
  String get openAccessibility => 'Ava juurdepääsetavus';

  @override
  String get guideAppleVoicesTitle => 'Neurokõne hääled on süsteemis';

  @override
  String get guideAppleVoicesText =>
      'Rakendus lisab need ise, kui see avatakse.';

  @override
  String get guideIosChooseTitle => 'Vali eesti hääl';

  @override
  String get guideIosChooseText =>
      'Settings → Accessibility → Spoken Content → Voices → Estonian';

  @override
  String get guideMacChooseTitle => 'Vali süsteemi hääleks Neurokõne hääl';

  @override
  String get guideMacChooseText =>
      'System Settings → Accessibility → Spoken Content → System voice';

  @override
  String get guideAppleUseTitle => 'Kasuta rakendustes';

  @override
  String get guideAppleUseText =>
      'Neurokõne hääl loeb rakendustes, kus saab valida eesti keele või hääle, näiteks siin süsteemi häälega.';

  @override
  String get guideIosNote =>
      '„Speak Selection“ ja „Speak Screen“ peavad eesti teksti soome keeleks, seega ei loe need seda Neurokõne häälega. Ka „Spoken Content“ seadetes „Detect Languages“ väljalülitamine ei aita: siis loevad need USA inglise keele või süsteemi keele häälega ning eesti keelt ei saa iOS-is süsteemi keeleks valida.';

  @override
  String get guideMacNote =>
      '„Speak Selection“ peab eesti teksti soome keeleks, seega ei loe see seda Neurokõne häälega. Ka „Spoken Content“ seadetes „Detect languages“ väljalülitamine ei aita: siis loeb see USA inglise keele või süsteemi keele häälega ning eesti keelt ei saa macOS-is süsteemi keeleks valida.';

  @override
  String version(String version) {
    return 'Versioon $version';
  }

  @override
  String get website => 'TartuNLP veebileht';

  @override
  String get privacyPolicy => 'Privaatsuspoliitika';

  @override
  String get licences => 'Avatud lähtekoodiga litsentsid';

  @override
  String get licencesText => 'Flutter, LiteRT, Vabamorf ja veel';

  @override
  String get feedback => 'Saada tagasisidet';

  @override
  String get feedbackText => 'GitHubis';

  @override
  String get welcomeTitle => 'Kümme eestikeelset häält';

  @override
  String get welcomeText =>
      'Neurokõne loeb teksti ette otse telefonis. Andmed ei lahku seadmest ja internetti pole vaja.';

  @override
  String get welcomeSystemTitle => 'Kasuta Neurokõnet ka väljaspool rakendust';

  @override
  String get welcomeSystemText =>
      'Kui Neurokõne on telefoni kõnesünteesi mootor, loevad TalkBack, „Vali ja kuula“ ja teised rakendused teksti sinu valitud häälega.';

  @override
  String get welcomeAppleText =>
      'Neurokõne hääled on ka seadme süsteemis, nii et rakendused, kus saab valida eesti keele või hääle, loevad nendega.';

  @override
  String get next => 'Edasi';

  @override
  String get skip => 'Jäta vahele';

  @override
  String get setUpSystemVoice => 'Seadista süsteemi hääl';

  @override
  String get later => 'Hiljem';

  @override
  String get openGuide => 'Ava juhend';

  @override
  String get shareAudio => 'Jaga heli';

  @override
  String get termsTitle => 'Kasutustingimused';

  @override
  String get termsIntro => 'Mudeli kasutamine on keelatud:';

  @override
  String get termsCommercial =>
      'ärilistel eesmärkidel, mis hõlmab sealhulgas, kuid mitte ainult, järgmisi tegevusi, tingimusel, et tegevusega taotletakse ärilisi eesmärke: reklaam, audioraamatute ja e-raamatute helindamine; filmid, videod, multimeedia; helisisu loomine ja tootmine, sh turundus- ja koolitusmaterjalid; podcastid. Äriline kasutus on lubatud üksnes eelneval kirjalikul nõusolekul.';

  @override
  String get termsImmoral => 'ebamoraalsetel või ebaeetilistel eesmärkidel;';

  @override
  String get termsPolitical =>
      'poliitilistel eesmärkidel, sealhulgas sõjalises valdkonnas.';

  @override
  String termsContact(String email) {
    return 'Lisateabe saamiseks või ärilise kasutuse loa taotlemiseks võtke ühendust aadressil $email.';
  }

  @override
  String get termsCheckbox =>
      'Olen kasutustingimustega tutvunud ja nõustun nendega';

  @override
  String get agree => 'Nõustun';

  @override
  String get cancel => 'Loobu';
}
