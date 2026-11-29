import 'package:flutter/material.dart';

/// The Style Blueprint's answer options — backend values (the `Literal`s in
/// `backend/app/schemas/profile.py`) with the labels, details and art the
/// user sees. One source for the onboarding steps and the profile hub's
/// edit sheets, so both ask (and read back) the same vocabulary.

const blueprintShoppingStyles = <(String, String)>[
  ('womens', 'Women’s Fashion'),
  ('mens', 'Men’s Fashion'),
  ('prefer_not_to_say', 'Prefer not to say'),
];

const blueprintAgeRanges = <(String?, String)>[
  ('18-24', '18–24'),
  ('25-34', '25–34'),
  ('35-44', '35–44'),
  ('45-54', '45–54'),
  ('55+', '55+'),
  (null, 'Prefer not to say'),
];

const blueprintAestheticsMens = <({String value, String label, String asset})>[
  (value: 'minimalist', label: 'Minimalist', asset: 'male/minimalist'),
  (value: 'rugged', label: 'Rugged', asset: 'male/rugged'),
  (value: 'professional', label: 'Professional', asset: 'male/professional'),
  (value: 'streetwear', label: 'Streetwear', asset: 'male/streetwear'),
  (value: 'smart_casual', label: 'Smart Casual', asset: 'male/smart_casual'),
  (value: 'avant_garde', label: 'Avant-Garde', asset: 'male/avant_garde'),
];

const blueprintAestheticsWomens =
    <({String value, String label, String asset})>[
      (value: 'minimalist', label: 'Minimalist', asset: 'female/minimalist'),
      (value: 'bohemian', label: 'Bohemian', asset: 'female/bohemian'),
      (
        value: 'professional',
        label: 'Professional',
        asset: 'female/professional',
      ),
      (value: 'streetwear', label: 'Streetwear', asset: 'female/streetwear'),
      (value: 'romantic', label: 'Romantic', asset: 'female/romantic'),
      (value: 'avant_garde', label: 'Avant-Garde', asset: 'female/avant_garde'),
    ];

const blueprintMicroAesthetics = <({String value, String label})>[
  (value: 'quiet_luxury', label: 'Quiet Luxury'),
  (value: 'french_chic', label: 'French Chic'),
  (value: 'monochrome', label: 'Monochrome'),
  (value: 'coastal_grandmother', label: 'Coastal Grandmother'),
  (value: 'artisanal_folk', label: 'Artisanal Folk'),
  (value: '90s_slouch', label: '90s Slouch'),
];

const blueprintUndertones =
    <({String value, String label, String hint, List<Color> gradient})>[
      (
        value: 'warm',
        label: 'Warm',
        hint: 'Gold jewellery suits you. Veins look greenish.',
        gradient: [Color(0xFFF0C9A0), Color(0xFFD8A474)],
      ),
      (
        value: 'cool',
        label: 'Cool',
        hint: 'Silver suits you. Veins look bluish.',
        gradient: [Color(0xFFE8C1C1), Color(0xFFD29A9A)],
      ),
      (
        value: 'neutral',
        label: 'Neutral',
        hint: 'Both silver and gold work effortlessly.',
        gradient: [Color(0xFFE6D2C1), Color(0xFFC8A990)],
      ),
    ];

const blueprintPalettes = <({String value, String label, List<Color> dots})>[
  (
    value: 'neutrals',
    label: 'Neutrals',
    dots: [Color(0xFF1C1A19), Color(0xFF807B77), Color(0xFFF5F0EA)],
  ),
  (
    value: 'earth_tones',
    label: 'Earth tones',
    dots: [Color(0xFF6B4530), Color(0xFFC89E78), Color(0xFF636F48)],
  ),
  (
    value: 'jewel_tones',
    label: 'Jewel tones',
    dots: [Color(0xFF1E2E4A), Color(0xFF1D503E), Color(0xFF652233)],
  ),
  (
    value: 'pastels',
    label: 'Pastels',
    dots: [Color(0xFFE8B8B8), Color(0xFFB6CCE2), Color(0xFFD4E2C8)],
  ),
  (
    value: 'black_white',
    label: 'Black & white',
    dots: [Color(0xFF121110), Color(0xFFFFFFFF), Color(0xFF555350)],
  ),
  (
    value: 'bold_bright',
    label: 'Bold & bright',
    dots: [Color(0xFF1E40AF), Color(0xFFE59E18), Color(0xFFDC2626)],
  ),
];

const blueprintOccupations = <({String value, String label})>[
  (value: 'office_corporate', label: 'Office / Corporate'),
  (value: 'business', label: 'Business'),
  (value: 'marketing', label: 'Marketing'),
  (value: 'media_communications', label: 'Media / Communications'),
  (value: 'tech_remote', label: 'Tech / Remote'),
  (value: 'creative_design', label: 'Creative / Design'),
  (value: 'healthcare', label: 'Healthcare'),
  (value: 'education', label: 'Education'),
  (value: 'trades_outdoor', label: 'Trades / Outdoor'),
  (value: 'hospitality_retail', label: 'Hospitality / Retail'),
  (value: 'student', label: 'Student'),
  (value: 'self_employed', label: 'Self-Employed'),
  (value: 'not_working', label: 'Not currently working'),
  (value: 'other', label: 'Other'),
];

const blueprintDressCodes = <({String value, String label})>[
  (value: 'casual', label: 'Casual'),
  (value: 'smart_casual', label: 'Smart Casual'),
  (value: 'business_casual', label: 'Business Casual'),
  (value: 'business_formal', label: 'Business Formal'),
  (value: 'uniform_other', label: 'Uniform'),
];

const blueprintDayFormality = <({String value, String label})>[
  (value: 'athleisure', label: 'Athleisure'),
  (value: 'casual', label: 'Casual'),
  (value: 'smart_casual', label: 'Smart casual'),
  (value: 'business', label: 'Business'),
  (value: 'formal', label: 'Formal'),
];

const blueprintImpressions = <({String value, String label})>[
  (value: 'work', label: 'Work / Professional settings'),
  (value: 'dating', label: 'Dating / Social situations'),
  (value: 'both', label: 'Both equally'),
];

const blueprintShoppingFeelings =
    <({String value, String label, String detail})>[
      (
        value: 'confident',
        label: 'Confident and in control',
        detail: 'I know what works for me and enjoy the process.',
      ),
      (
        value: 'necessity',
        label: 'It’s just a necessity',
        detail: 'I want to look good but don’t want to spend time on it.',
      ),
      (
        value: 'frustrated',
        label: 'Often frustrated',
        detail: 'I struggle to find things that fit or look right.',
      ),
      (
        value: 'exploring',
        label: 'Ready for a change',
        detail: 'I want to elevate my style but don’t know where to start.',
      ),
    ];

const blueprintAccessories =
    <({String value, String label, List<IconData> icons, String badge})>[
      (
        value: 'none',
        label: 'None at all',
        icons: [Icons.do_not_disturb_on_outlined],
        badge: 'Pure clean',
      ),
      (
        value: 'minimal',
        label: 'Minimal, 1 to 3',
        icons: [Icons.watch_outlined, Icons.auto_awesome_outlined],
        badge: 'Classic',
      ),
      (
        value: 'statement',
        label: 'Statement pieces',
        icons: [Icons.diamond_outlined, Icons.local_activity_outlined],
        badge: 'Expressive',
      ),
    ];

const blueprintBrandTiers =
    <
      ({
        String value,
        String label,
        String price,
        List<String> examples,
        String? note,
      })
    >[
      (
        value: 'fast_fashion',
        label: 'Accessible / Fast fashion',
        price: 'Usually under \$75 an item',
        examples: ['Zara', 'H&M', 'Uniqlo', 'Joe Fresh'],
        note: null,
      ),
      (
        value: 'premium',
        label: 'Premium brands',
        price: 'Usually \$75 to \$250 an item',
        examples: ['Aritzia', 'Theory', 'Vince'],
        note: null,
      ),
      (
        value: 'luxury',
        label: 'Designer / Luxury',
        price: 'Usually \$250 and up',
        examples: ['Max Mara', 'Saint Laurent', 'Loro Piana'],
        note: null,
      ),
      (
        value: 'mix',
        label: 'A high-low mix',
        price: 'A bit of everything',
        examples: [],
        note: 'e.g. Basics from one tier, statement pieces from another',
      ),
    ];

const blueprintThreeMonthFeelings = <(String, String)>[
  ('confident_anywhere', 'Confident wherever I go'),
  ('found_my_look', 'Like I’ve finally found my look'),
  ('excited_not_stressed', 'Excited to get dressed, not stressed'),
  ('proud_no_second_guessing', 'Proud to show up without second-guessing'),
];

const blueprintStyleGoals = <(String, String)>[
  ('time_saving', 'Spend less time choosing outfits'),
  ('polished', 'Look more polished & put-together'),
  ('maximize_wardrobe', 'Make the most of clothes I already own'),
  ('discover_style', 'Discover my personal style'),
  ('confidence', 'Feel more confident in what I wear'),
  ('reduce_clutter', 'Reduce closet clutter & decision fatigue'),
];

const blueprintFitTopsWomens = <(String, String)>[
  ('slim', 'Slim fitted'),
  ('regular', 'Regular fit'),
  ('loose', 'Loose'),
];

const blueprintFitBottomsWomens = <(String, String)>[
  ('skinny', 'Skinny fit'),
  ('relaxed', 'Relaxed fit'),
  ('baggy', 'Baggy'),
];

const blueprintFitTopsMens = <(String, String)>[
  ('slim', 'Slim'),
  ('regular', 'Regular'),
  ('loose', 'Relaxed'),
];

const blueprintFitBottomsMens = <(String, String)>[
  ('skinny', 'Slim'),
  ('relaxed', 'Straight'),
  ('baggy', 'Relaxed'),
];

const blueprintFitTopsNeutral = <(String, String)>[
  ('slim', 'Fitted'),
  ('regular', 'Regular'),
  ('loose', 'Oversized'),
];

const blueprintFitBottomsNeutral = <(String, String)>[
  ('skinny', 'Slim'),
  ('relaxed', 'Straight'),
  ('baggy', 'Wide'),
];
