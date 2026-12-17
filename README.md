# AquaVanguard

**Find unsafe water. Treat it. Prove it's cleaner.**

AquaVanguard is a project I started because I wanted to explore how technology could help people deal with water-quality concerns in their communities.

Sometimes, people notice that a water source looks unusual, has an unpleasant smell, or is close to possible pollution. But noticing a problem is only the beginning. People still need a way to report what they see, understand why it might be concerning, know what steps they can take, and eventually find out whether anything has improved.

I wanted to bring those steps together in one platform.

That's how AquaVanguard started.

**Live project:** https://aquavanguard1.netlify.app

---

## The idea behind AquaVanguard

I didn't want to build just another platform that collects complaints about water. I wanted to build something that connects reporting to action and follow-up.

The project is built around four main stages:

**Report → Diagnose → Act → Verify**

Each stage has a specific purpose.

### 1. Report

People should be able to report a water source without needing to understand water science first.

The reporting process allows users to provide information about a source, its location, its type, and what they have observed. Photos can also help provide context.

The idea is to make it easier to document possible problems instead of leaving observations scattered or unreported.

### 2. Diagnose

Not every unusual-looking water source has the same problem.

AquaVanguard uses the information provided in a report, such as water appearance, unusual smell, nearby pollution and flooding, to produce a preliminary risk indication.

The intention is to help users understand why a report may deserve attention rather than simply displaying a warning without an explanation.

These results are preliminary assessments based on observations. They are not laboratory results and cannot establish whether water is safe to drink.

### 3. Act

Knowing that something might be wrong is not enough. People also need to know what to do next.

The Act section provides educational water-safety guidance based on the type of concern. It includes illustrated guides, videos and practical planning information.

I also wanted important guidance to remain accessible when internet connectivity is unavailable, which is why offline guides are part of the project.

### 4. Verify

This is an important part of the original vision.

Reporting a problem and providing advice should not be where the process ends. There should eventually be a way to follow up and establish whether a concern has actually been investigated or addressed.

AquaVanguard is designed to support follow-up records and a verification process involving qualified professionals or relevant organisations.

A community observation should not automatically become a verified result. Independent review and appropriate testing are important before making claims about water quality.

---

## What makes AquaVanguard different?

The main idea is the connection between the four stages.

Many people can notice a possible water-quality problem. The challenge is what happens after that observation.

I wanted AquaVanguard to connect:

- Community reporting.
- Location-based information.
- Preliminary assessment of reported concerns.
- Practical water-safety guidance.
- Follow-up and professional verification.

I also wanted the platform to distinguish between a report submitted by a community member and information that has actually been reviewed by someone qualified to do so.

That distinction matters. A report is useful information, but it should not automatically be treated as proof.

---

## Features and current development

AquaVanguard is an evolving project. Some parts are already implemented, while others are still being developed and connected.

### Interactive map

The Map section uses Google Maps to give users a geographical view of reported water sources.

The idea is simple: users should be able to explore reported locations and understand where concerns have been documented.

The map is intended to distinguish between locations with reports and locations without reports. A place should not be labelled as problematic simply because someone tapped it on the map.

### Community reporting

The reporting system is intended to collect observations from people who encounter possible water-quality concerns.

Reports can include information about the source, location, visible conditions and supporting photos.

I am working on connecting this experience to a shared database so that community information can eventually be managed beyond a single browser.

### Preliminary risk assessment

The Diagnose section considers the information supplied by users and provides a preliminary indication of the level of concern.

The goal is to make the reasoning understandable instead of presenting a result without explaining what contributed to it.

### Water-safety guidance

The Act section provides educational information and guidance for different situations, including cloudy water, flooding, possible contamination and water shortages.

### Verification

The longer-term verification system is intended to give qualified professionals, organisations and relevant authorities a way to review community observations.

The goal is to create a clearer distinction between unreviewed reports and information that has received independent attention.

---

## Technology

AquaVanguard is being developed as a web application.

The current technology includes:

- **HTML, CSS and JavaScript:** the application interface and interactive features.
- **Google Maps:** geographical display and location-based interaction.
- **Supabase:** backend services and database integration.
- **Netlify:** hosting and deployment.

I chose to build it as a web application so that people can access it without having to install a conventional desktop application.

---

## Development status

AquaVanguard is a working prototype, but I am still developing it.

The interactive map is connected to Google Maps, and the Supabase backend connection has been established. I am continuing to work on the reporting, shared-data and authentication experience.

The professional verification process is also an area that requires further development.

I would rather be clear about what currently works than present planned features as if they were already complete.

---

## What I want to build next

There are several things I want to improve as AquaVanguard develops:

1. **Complete community reporting:** make sure reports can be submitted and retrieved through the shared backend.
2. **Improve the map experience:** display relevant reported locations and their review status clearly.
3. **Develop professional verification:** establish a responsible process for reviewing observations and supporting evidence.
4. **Improve authentication:** provide a reliable way for users to access the platform.
5. **Expand accessibility:** make essential water-safety information easier to access, including when connectivity is limited.
6. **Community involvement:** eventually test the platform with real users and learn from the people it is intended to serve.

---

## The bigger vision

I don't see AquaVanguard as just a reporting form or a map.

I want it to become a platform where information about water-quality concerns can move from the people who notice them to the people and organisations capable of investigating them.

A community member should be able to report a concern. Someone else should be able to understand the report. Appropriate guidance should be available, and there should eventually be a way to follow up on what happened.

I know there is still a lot to build, especially around real-world testing, professional involvement and community adoption.

But that's the direction I want to take AquaVanguard.

**Find unsafe water. Treat it. Prove it's cleaner.**

---

## Important note

AquaVanguard is an educational and information platform under development. It does not independently test water, identify every possible contaminant, certify water as safe or replace laboratory testing and qualified professional advice.

A preliminary risk indication is not a laboratory diagnosis. Any real-world verification must rely on appropriate testing and independent review.
