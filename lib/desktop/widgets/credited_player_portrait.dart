import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

/// Cropped avatars use the same license as the original photograph.
enum PortraitLicense {
  by20('CC BY 2.0', 'by/2.0'),
  by30('CC BY 3.0', 'by/3.0'),
  by40('CC BY 4.0', 'by/4.0'),
  bysa20('CC BY-SA 2.0', 'by-sa/2.0'),
  bysa30nl('CC BY-SA 3.0 nl', 'by-sa/3.0/nl'),
  bysa30('CC BY-SA 3.0', 'by-sa/3.0'),
  bysa40('CC BY-SA 4.0', 'by-sa/4.0');

  const PortraitLicense(this.label, this.path);
  final String label;
  final String path;
  String get url => 'https://creativecommons.org/licenses/$path/';
}

/// Only use named FIDE event images, CC0, public domain, CC BY or CC BY-SA.
/// The exact FIDE ID prevents matches to similarly named or reused profiles.
/// The stored JPEG is already framed. Apply zoom only to the source fallback.
/// If replacing an imported photo, update its credit here as well.
typedef CreatorPortrait =
    ({
      String thumbnail,
      String source,
      String credit,
      ({PortraitLicense license, String title})? attribution,
      Alignment alignment,
      double zoom,
    });

const creatorPortraits = <String, CreatorPortrait>{
  // Alba De Lomas Busquets
  '24585289': (
    thumbnail:
        'https://live.staticflickr.com/65535/53075220964_2d570329e5_n.jpg',
    source: 'https://www.flickr.com/photos/feva/53075220964',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (license: PortraitLicense.by20, title: 'Alba de Lomas (ESP)'),
    alignment: Alignment(0, -1),
    zoom: 1.092,
  ),
  // Aleksandr Shimanov
  '4198603': (
    thumbnail:
        'https://live.staticflickr.com/65535/54229249559_505f887ded_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54229249559',
    credit: 'Lennart Ootes / FIDE · World Rapid & Blitz 2024',
    attribution: null,
    alignment: Alignment(0.325, -1),
    zoom: 1.386,
  ),
  // Alessia Carmen Santeramo
  '850810': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/0/03/Santeramo%2C_Alessia_2019_Radenci.jpg/330px-Santeramo%2C_Alessia_2019_Radenci.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Santeramo,_Alessia_2019_Radenci.jpg',
    credit: 'MBIHund',
    attribution: (
      license: PortraitLicense.bysa40,
      title: 'Santeramo, Alessia 2019 Radenci.jpg',
    ),
    alignment: Alignment(-0.019, -1),
    zoom: 1.486,
  ),
  // Alexandra Botez
  '2603365': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/a/ac/AlexandraBotez_Trivia.png/330px-AlexandraBotez_Trivia.png',
    source: 'https://commons.wikimedia.org/wiki/File:AlexandraBotez_Trivia.png',
    credit: 'Optic Gaming',
    attribution: (
      license: PortraitLicense.by30,
      title: 'AlexandraBotez Trivia.png',
    ),
    alignment: Alignment(-0.194, -1),
    zoom: 1.231,
  ),
  // Alvar Alonso Rosell
  '2270544': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/0/07/Alvar_Alonso_Barcelona_2016.jpg/330px-Alvar_Alonso_Barcelona_2016.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Alvar_Alonso_Barcelona_2016.jpg',
    credit: 'Picapedres',
    attribution: (
      license: PortraitLicense.bysa40,
      title: 'Alvar Alonso Barcelona 2016.jpg',
    ),
    alignment: Alignment(0.075, -0.926),
    zoom: 1.473,
  ),
  // Andrea Botez
  '2614324': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/9/91/AndreaBotezTwitchcon2022.jpg/330px-AndreaBotezTwitchcon2022.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:AndreaBotezTwitchcon2022.jpg',
    credit: 'MattKC',
    attribution: (
      license: PortraitLicense.bysa40,
      title: 'AndreaBotezTwitchcon2022.jpg',
    ),
    alignment: Alignment(-0.654, -0.469),
    zoom: 1.187,
  ),
  // Andrew Tang
  '2059630': (
    thumbnail:
        'https://live.staticflickr.com/65535/52593349181_2f52c98990_n.jpg',
    source: 'https://www.flickr.com/photos/fide/52593349181',
    credit: 'Lennart Ootes / FIDE · World Rapid & Blitz 2022',
    attribution: null,
    alignment: Alignment(0.724, -1),
    zoom: 1.518,
  ),
  // Angelika Valkova
  '14129272': (
    thumbnail:
        'https://live.staticflickr.com/65535/54769375448_eeab26b70a_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54769375448',
    credit: 'Michał Walusza / FIDE · Grand Swiss 2025',
    attribution: null,
    alignment: Alignment(-0.69, -0.252),
    zoom: 2.878,
  ),
  // Anna Cramling Bellon
  '32009232': (
    thumbnail:
        'https://live.staticflickr.com/65535/54004757309_2ab7c3dfdd_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54004757309',
    credit: 'Michał Walusza / FIDE · Budapest Olympiad 2024',
    attribution: null,
    alignment: Alignment(0.728, -1),
    zoom: 1.411,
  ),
  // Anna Kantane
  '1135988': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/7/72/2022-Anna-Kantane.JPG/330px-2022-Anna-Kantane.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2022-Anna-Kantane.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2022-Anna-Kantane.JPG',
    ),
    alignment: Alignment(-0.791, -1),
    zoom: 1.255,
  ),
  // Antonina Gora
  '1148290': (
    thumbnail:
        'https://live.staticflickr.com/65535/55541727631_72f43bfb34_n.jpg',
    source: 'https://www.flickr.com/photos/fide/55541727631',
    credit: 'Michał Walusza / FIDE · Samarkand Olympiad 2026',
    attribution: null,
    alignment: Alignment(0.162, -0.415),
    zoom: 2.367,
  ),
  // Christopher Noe
  '24692018': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/1/11/2019-Christopher-Noe.JPG/330px-2019-Christopher-Noe.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2019-Christopher-Noe.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2019-Christopher-Noe.JPG',
    ),
    alignment: Alignment(-0.301, -0.784),
    zoom: 1.454,
  ),
  // Dawid Czerw
  '1145746': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/5e/2019-Dawid-Czerw.JPG/330px-2019-Dawid-Czerw.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2019-Dawid-Czerw.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2019-Dawid-Czerw.JPG',
    ),
    alignment: Alignment(-0.881, -0.814),
    zoom: 1.341,
  ),
  // Dirk Paulsen
  '4601343': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/55/Paulsen_dirk_20100521_berlin.jpg/330px-Paulsen_dirk_20100521_berlin.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Paulsen_dirk_20100521_berlin.jpg',
    credit: 'Frank Hoppe · Public domain',
    attribution: null,
    alignment: Alignment(0, -0.25),
    zoom: 1,
  ),
  // Ellen Fredericia Nilssen
  '1441230': (
    thumbnail:
        'https://live.staticflickr.com/65535/52251059668_782d6c7770_n.jpg',
    source: 'https://www.flickr.com/photos/fide/52251059668',
    credit: 'Lennart Ootes / FIDE · Chennai Olympiad 2022',
    attribution: null,
    alignment: Alignment(0.48, -1),
    zoom: 1.23,
  ),
  // Eric Hansen
  '2606771': (
    thumbnail:
        'https://live.staticflickr.com/65535/52265951652_b100386bdc_n.jpg',
    source: 'https://www.flickr.com/photos/fide/52265951652',
    credit: 'Lennart Ootes / FIDE · Chennai Olympiad 2022',
    attribution: null,
    alignment: Alignment(0.383, -1),
    zoom: 1.84,
  ),
  // Ethan Saya
  '26095181': (
    thumbnail:
        'https://live.staticflickr.com/65535/52239504497_042c805685_n.jpg',
    source: 'https://www.flickr.com/photos/feva/52239504497',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (
      license: PortraitLicense.by20,
      title: '20220725 Ethan Saya (FRA)',
    ),
    alignment: Alignment(0.122, -0.862),
    zoom: 1.626,
  ),
  // Hannah Sayce
  '3250695': (
    thumbnail:
        'https://live.staticflickr.com/65535/53871499854_e25aab3322_n.jpg',
    source: 'https://www.flickr.com/photos/feva/53871499854',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (
      license: PortraitLicense.by20,
      title: '20240721 Andorra Open R02 - Hannah Sayce (AUS)',
    ),
    alignment: Alignment(0.023, -0.758),
    zoom: 1.253,
  ),
  // Ingvar Thor Johannesson
  '2301490': (
    thumbnail:
        'https://live.staticflickr.com/65535/52462869621_0ec6dd8a11_n.jpg',
    source: 'https://www.flickr.com/photos/fide/52462869621',
    credit: 'FIDE · World Fischer Random 2022',
    attribution: null,
    alignment: Alignment(-0.299, -1),
    zoom: 1.054,
  ),
  // Ivan Schitco
  '13905465': (
    thumbnail:
        'https://live.staticflickr.com/65535/53095199806_0d662d3762_n.jpg',
    source: 'https://www.flickr.com/photos/fide/53095199806',
    credit: 'Anna Shtourman / FIDE · Baku World Cup 2023',
    attribution: null,
    alignment: Alignment(-0.065, -0.636),
    zoom: 1.183,
  ),
  // Jakub Kosakowski
  '1185080': (
    thumbnail:
        'https://live.staticflickr.com/65535/55552423933_42eb50a08d_n.jpg',
    source: 'https://www.flickr.com/photos/fide/55552423933',
    credit: 'Michał Walusza / FIDE · Samarkand Olympiad 2026',
    attribution: null,
    alignment: Alignment(0.972, -1),
    zoom: 2.009,
  ),
  // Jesse Kraai
  '2002035': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/2/25/Jesse_Kraai_2011.jpg/330px-Jesse_Kraai_2011.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:Jesse_Kraai_2011.jpg',
    credit: 'Macauley Peterson',
    attribution: (
      license: PortraitLicense.bysa30,
      title: 'Jesse Kraai 2011.jpg',
    ),
    alignment: Alignment(0.235, -1),
    zoom: 1.86,
  ),
  // John Bartholomew
  '2019353': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/4/44/London_Chess_Classic_2016_Day3-15_%2831493243111%29.jpg/330px-London_Chess_Classic_2016_Day3-15_%2831493243111%29.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:London_Chess_Classic_2016_Day3-15_(31493243111).jpg',
    credit: 'Wolfgang Jekel',
    attribution: (
      license: PortraitLicense.by20,
      title: 'London Chess Classic 2016 Day3-15 (31493243111).jpg',
    ),
    alignment: Alignment(-0.167, -1),
    zoom: 1.358,
  ),
  // Jose Carlos Ibarra Jerez
  '2226332': (
    thumbnail:
        'https://live.staticflickr.com/65535/54228737406_dc9c144bd0_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54228737406',
    credit: 'Lennart Ootes / FIDE · World Rapid & Blitz 2024',
    attribution: null,
    alignment: Alignment(0.402, -0.845),
    zoom: 2,
  ),
  // Jose Fernando Cuenca Jimenez
  '2255570': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/56/JoseCuenca.jpg/330px-JoseCuenca.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:JoseCuenca.jpg',
    credit: 'Wikimedia Commons · Public domain',
    attribution: null,
    alignment: Alignment(0.361, -1),
    zoom: 1.574,
  ),
  // Julien Song
  '659487': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/0/05/P35200982D6787597G_%28cropped%29.jpg/330px-P35200982D6787597G_%28cropped%29.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:P35200982D6787597G_(cropped).jpg',
    credit: 'Rydfdg · CC0',
    attribution: null,
    alignment: Alignment(0.53, -1),
    zoom: 1.796,
  ),
  // Katharina Reinecke
  '12929727': (
    thumbnail:
        'https://live.staticflickr.com/65535/53876470029_1e998fb933_n.jpg',
    source: 'https://www.flickr.com/photos/feva/53876470029',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (
      license: PortraitLicense.by20,
      title: '20240723 Andorra Open R04 - WCM Katharina Reinecke (GER)',
    ),
    alignment: Alignment(0.556, -0.656),
    zoom: 1.268,
  ),
  // Kevin Cupid
  '7700512': (
    thumbnail:
        'https://live.staticflickr.com/65535/53994921628_9f73b1d8eb_n.jpg',
    source: 'https://www.flickr.com/photos/fide/53994921628',
    credit: 'Mark Livshitz / FIDE · Budapest Olympiad 2024',
    attribution: null,
    alignment: Alignment(-0.012, -1),
    zoom: 1.449,
  ),
  // Lawrence Trent
  '408638': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/7/70/Lawrence_Trent_%28ENG%29.jpg/330px-Lawrence_Trent_%28ENG%29.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:Lawrence_Trent_(ENG).jpg',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (
      license: PortraitLicense.by20,
      title: 'Lawrence Trent (ENG).jpg',
    ),
    alignment: Alignment(-0.016, -1),
    zoom: 1.634,
  ),
  // Luca Jr Moroni
  '865834': (
    thumbnail:
        'https://live.staticflickr.com/65535/55540152525_3d4da72081_n.jpg',
    source: 'https://www.flickr.com/photos/fide/55540152525',
    credit: 'Michał Walusza / FIDE · Samarkand Olympiad 2026',
    attribution: null,
    alignment: Alignment(1, -0.758),
    zoom: 1.868,
  ),
  // Marcin Krzyzanowski
  '1132199': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/6/67/2021-Marcin-Krzyzanowski.JPG/330px-2021-Marcin-Krzyzanowski.JPG',
    source:
        'https://commons.wikimedia.org/wiki/File:2021-Marcin-Krzyzanowski.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2021-Marcin-Krzyzanowski.JPG',
    ),
    alignment: Alignment(-0.432, -1),
    zoom: 1.364,
  ),
  // Mateusz Bobula
  '1126776': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/9/9a/Bobula_Mateusz.jpg/330px-Bobula_Mateusz.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:Bobula_Mateusz.jpg',
    credit: 'Paweł Suwarski · Public domain',
    attribution: null,
    alignment: Alignment(0.429, -1),
    zoom: 1.514,
  ),
  // Maurice Ashley
  '2001012': (
    thumbnail:
        'https://live.staticflickr.com/65535/55694201022_9b51776e84_n.jpg',
    source: 'https://www.flickr.com/photos/fide/55694201022',
    credit: 'Michał Walusza / FIDE · World Championship 2026',
    attribution: null,
    alignment: Alignment(0, -0.628),
    zoom: 1.217,
  ),
  // Natacha Benmesbah
  '642002': (
    thumbnail:
        'https://live.staticflickr.com/65535/54009354283_07dd866487_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54009354283',
    credit: 'Mark Livshitz / FIDE · Budapest Olympiad 2024',
    attribution: null,
    alignment: Alignment(0.165, -0.974),
    zoom: 1.555,
  ),
  // Nitzan Steinberg
  '2801795': (
    thumbnail:
        'https://live.staticflickr.com/4315/35349481003_f2b395b7f5_n.jpg',
    source: 'https://www.flickr.com/photos/feva/35349481003',
    credit: 'Federació d\'Escacs Valls d\'Andorra',
    attribution: (
      license: PortraitLicense.by20,
      title: 'Nitzan Steinberg (ISR)',
    ),
    alignment: Alignment(0.184, -1),
    zoom: 1.469,
  ),
  // Priyanka Nutakki
  '25049615': (
    thumbnail:
        'https://live.staticflickr.com/65535/54236854283_5918bdbbbd_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54236854283',
    credit: 'Lennart Ootes / FIDE · World Rapid & Blitz 2024',
    attribution: null,
    alignment: Alignment(-0.467, 0.188),
    zoom: 2.11,
  ),
  // Rafael Leitao
  '2101246': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/50/RafaelLeitao12.jpg/330px-RafaelLeitao12.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:RafaelLeitao12.jpg',
    credit: 'Stefan64',
    attribution: (license: PortraitLicense.bysa30, title: 'RafaelLeitao12.jpg'),
    alignment: Alignment(0.462, -0.83),
    zoom: 1.46,
  ),
  // Rasmus Svane
  '4657101': (
    thumbnail:
        'https://live.staticflickr.com/65535/54779551962_42574aec46_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54779551962',
    credit: 'Michał Walusza / FIDE · Grand Swiss 2025',
    attribution: null,
    alignment: Alignment(-0.738, -1),
    zoom: 2.029,
  ),
  // Sarah El Barbry
  '26051419': (
    thumbnail:
        'https://live.staticflickr.com/65535/55550177824_7a51992e20_n.jpg',
    source: 'https://www.flickr.com/photos/fide/55550177824',
    credit: 'Michał Walusza / FIDE · Samarkand Olympiad 2026',
    attribution: null,
    alignment: Alignment(-0.135, -0.888),
    zoom: 1.21,
  ),
  // Sergei Shipov
  '4113624': (
    thumbnail:
        'https://live.staticflickr.com/65535/51140128018_ff1332ccb9_n.jpg',
    source: 'https://www.flickr.com/photos/fide/51140128018',
    credit: 'Lennart Ootes / FIDE · Candidates 2021',
    attribution: null,
    alignment: Alignment(-0.529, -0.84),
    zoom: 1.752,
  ),
  // Sergey Makarichev
  '4100468': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/7/78/Sergei_Makarichev_1975.jpg/330px-Sergei_Makarichev_1975.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Sergei_Makarichev_1975.jpg',
    credit: 'Rob Bogaerts for Anefo',
    attribution: (
      license: PortraitLicense.bysa30nl,
      title: 'Sergei Makarichev 1975.jpg',
    ),
    alignment: Alignment(0.451, -0.596),
    zoom: 1.521,
  ),
  // Simon K Williams
  '404454': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/55/Simon_Williams_%28born_1979%29_-31063444013.jpg/330px-Simon_Williams_%28born_1979%29_-31063444013.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Simon_Williams_(born_1979)_-31063444013.jpg',
    credit: 'Wolfgang Jekel',
    attribution: (
      license: PortraitLicense.by20,
      title: 'Simon Williams (born 1979) -31063444013.jpg',
    ),
    alignment: Alignment(-0.604, -0.72),
    zoom: 1.381,
  ),
  // Sonja Maria Bluhm
  '24654027': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/6/67/Bluhm%2CSonja_Maria_2013_Ragaz.jpg/330px-Bluhm%2CSonja_Maria_2013_Ragaz.jpg',
    source:
        'https://commons.wikimedia.org/wiki/File:Bluhm,Sonja_Maria_2013_Ragaz.jpg',
    credit: 'GFHund',
    attribution: (
      license: PortraitLicense.by30,
      title: 'Bluhm,Sonja Maria 2013 Ragaz.jpg',
    ),
    alignment: Alignment(0.165, -1),
    zoom: 1.315,
  ),
  // Steven Zierk
  '2034255': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/5/57/Steven_Zierk_2010.jpg/330px-Steven_Zierk_2010.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:Steven_Zierk_2010.jpg',
    credit: 'Andreas Kontokanis',
    attribution: (
      license: PortraitLicense.bysa20,
      title: 'Steven Zierk 2010.jpg',
    ),
    alignment: Alignment(-0.014, -1),
    zoom: 1.813,
  ),
  // Svitlana Demchenko
  '14149893': (
    thumbnail:
        'https://live.staticflickr.com/65535/54005139099_a8bb856cae_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54005139099',
    credit: 'Maria Emelianova / FIDE · Budapest Olympiad 2024',
    attribution: null,
    alignment: Alignment(-0.5, -0.704),
    zoom: 1.614,
  ),
  // Tallulah Roberts
  '15600572': (
    thumbnail:
        'https://live.staticflickr.com/65535/52251728189_33d7919c83_n.jpg',
    source: 'https://www.flickr.com/photos/fide/52251728189',
    credit: 'Lennart Ootes / FIDE · Chennai Olympiad 2022',
    attribution: null,
    alignment: Alignment(0.716, -1),
    zoom: 1.582,
  ),
  // Tea Gueci
  '872342': (
    thumbnail:
        'https://live.staticflickr.com/65535/54009787443_40d3b75635_n.jpg',
    source: 'https://www.flickr.com/photos/fide/54009787443',
    credit: 'Michał Walusza / FIDE · Budapest Olympiad 2024',
    attribution: null,
    alignment: Alignment(0.957, -1),
    zoom: 1.566,
  ),
  // Tomasz Jaskolka
  '1170791': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/b/b5/2021-Tomasz-Jaskolka.JPG/330px-2021-Tomasz-Jaskolka.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2021-Tomasz-Jaskolka.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2021-Tomasz-Jaskolka.JPG',
    ),
    alignment: Alignment(0.064, -0.863),
    zoom: 1.493,
  ),
  // Tryfon C Gavriel
  '403105': (
    thumbnail: 'https://live.staticflickr.com/5207/5249294360_1d74aaba92_n.jpg',
    source: 'https://www.flickr.com/photos/adamraoof/5249294360',
    credit: 'Adam Raoof',
    attribution: (license: PortraitLicense.by20, title: 'Tryfon Gavriel'),
    alignment: Alignment(-0.181, -0.333),
    zoom: 2.124,
  ),
  // Vojtech Plat
  '325740': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/d/d7/2021-Vojtech-Plat.JPG/330px-2021-Vojtech-Plat.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2021-Vojtech-Plat.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2021-Vojtech-Plat.JPG',
    ),
    alignment: Alignment(-0.295, -0.888),
    zoom: 1.587,
  ),
  // William Graif
  '2609835': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/8/88/William_Graif_--_2022_Chicago_Open.png/330px-William_Graif_--_2022_Chicago_Open.png',
    source:
        'https://commons.wikimedia.org/wiki/File:William_Graif_--_2022_Chicago_Open.png',
    credit: 'Chessy12',
    attribution: (
      license: PortraitLicense.by40,
      title: 'William Graif -- 2022 Chicago Open.png',
    ),
    alignment: Alignment(0.375, -1),
    zoom: 1.51,
  ),
  // Yosha Iglesias
  '637823': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/0/04/Yosha_Iglesias.jpg/330px-Yosha_Iglesias.jpg',
    source: 'https://commons.wikimedia.org/wiki/File:Yosha_Iglesias.jpg',
    credit: 'Nathalie Daubry',
    attribution: (license: PortraitLicense.by40, title: 'Yosha Iglesias.jpg'),
    alignment: Alignment(-0.314, -0.94),
    zoom: 1.467,
  ),
  // Zbigniew Pakleza
  '1119290': (
    thumbnail:
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/a/a4/2021-Zbigniew-Pakleza.JPG/330px-2021-Zbigniew-Pakleza.JPG',
    source: 'https://commons.wikimedia.org/wiki/File:2021-Zbigniew-Pakleza.JPG',
    credit: 'Krzysztof Szeląg',
    attribution: (
      license: PortraitLicense.bysa40,
      title: '2021-Zbigniew-Pakleza.JPG',
    ),
    alignment: Alignment(-0.411, -1),
    zoom: 1.404,
  ),
};

TextStyle _caption(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.55);

/// Both the shared Storage object and its fallback carry the same credit.
class CreditedPlayerPortrait extends StatelessWidget {
  const CreditedPlayerPortrait({
    super.key,
    required this.photo,
    required this.name,
    required this.storageUrl,
    required this.size,
    required this.radius,
    required this.placeholder,
    required this.onLink,
  });

  final CreatorPortrait photo;
  final String name;
  final String? storageUrl;
  final double size;
  final double radius;
  final Widget placeholder;
  final ValueChanged<String> onLink;

  void _showCredit(BuildContext context) {
    unawaited(
      showDesktopFDialog<void>(
        context: context,
        builder: (ctx, _, animation) {
          void open(String href) {
            Navigator.of(ctx).pop();
            onLink(href);
          }

          return FTheme(
            data: ctx.chessColors.forui,
            child: FDialog(
              animation: animation,
              constraints: const BoxConstraints(maxWidth: 360),
              title: Row(
                children: [
                  Expanded(child: Text(name, textAlign: TextAlign.start)),
                  DesktopDialogIconButton(
                    icon: FIcons.x,
                    tooltip: 'Close photo credit',
                    onPress: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              body: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text('Photo by ${photo.credit}', textAlign: TextAlign.start),
                  if (photo.attribution case final details?) ...[
                    Text(
                      details.title,
                      style: _caption(context),
                      textAlign: TextAlign.start,
                    ),
                    Text(
                      'Cropped for display under ${details.license.label}.',
                      textAlign: TextAlign.start,
                      style: _caption(context),
                    ),
                  ],
                ],
              ),
              actions: [
                DesktopDialogButton(
                  label: 'Original photo',
                  icon: FIcons.arrowUpRight,
                  fillWidth: true,
                  onPress: () => open(photo.source),
                ),
                if (photo.attribution case final details?)
                  DesktopDialogButton(
                    label: details.license.label,
                    icon: FIcons.arrowUpRight,
                    fillWidth: true,
                    tone: DesktopDialogButtonTone.ghost,
                    onPress: () => open(details.license.url),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget load(String url, {required bool original}) => Image.network(
      url,
      fit: BoxFit.cover,
      alignment: original ? photo.alignment : Alignment.center,
      excludeFromSemantics: true,
      errorBuilder:
          (_, _, _) =>
              original ? placeholder : load(photo.thumbnail, original: true),
      frameBuilder: (_, image, frame, _) {
        if (frame == null) return placeholder;
        return DesktopTooltip(
          message: 'Photo: ${photo.credit}',
          child: DesktopKeyboardAction(
            label: 'Photo of $name by ${photo.credit}. View photo credit',
            onPress: () => _showCredit(context),
            focusRingRadius: radius,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: SizedBox.square(
                dimension: size,
                child:
                    original
                        ? Transform.scale(
                          scale: photo.zoom,
                          alignment: photo.alignment,
                          child: image,
                        )
                        : image,
              ),
            ),
          ),
        );
      },
    );
    return SizedBox.square(
      dimension: size,
      child: load(storageUrl ?? photo.thumbnail, original: storageUrl == null),
    );
  }
}
