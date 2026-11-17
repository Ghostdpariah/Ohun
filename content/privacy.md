**DRAFT FOR LEGAL REVIEW. NOT LEGAL ADVICE.** This is a plain description of what Ohun stores, for how long, and who can see it, written by the person who built the app so that a lawyer can check it against what the law requires. It has not been reviewed by a lawyer, it is not a statement of your legal rights, and it will be replaced in full, like the [Terms](/terms). It is meant to be accurate about what the app does today. Where it is not sure, it says so at the end.

# What Ohun stores about you

**Your account**
- **Your email address.** It is how you sign in, there is no password, and it is never shown to another member.
- **That you agreed to the Terms and this document**, which version, when, and that you confirmed you are 18 or older.
- **Which invite link or code you joined through**, so the person who invited you can see a count.
- **Whether you are a manager or an admin**, if you are.

**What you choose to share**
- **Your display name**, and up to six profile photos. Each photo has a setting: Everyone, Matches only, or Hidden.
- **Your taste**: the genres and intents you pick, and up to three songs you pin. A pinned song is only its title and artist.
- **Your contact handles**: a WhatsApp number and an Instagram name, if you add them.
- **About you, if you add it**: your department, your level (100L to 600L, or Postgraduate), up to four music skills, and one prompt with an answer of up to 120 characters. All of it is optional, and all of it is shown on your match card.
- **OAU verification, if you choose it.** You give an address ending in @student.oauife.edu.ng and we email a six-digit code to it. We do not keep that address. We keep a one-way scrambled version of it (made with a secret only the app holds), so the same student address cannot verify two accounts; a one-way scrambled version of the code while it waits to be used; a masked version of the address (its first letter and the domain) so we can show you where the code went; and the date you were verified. Other members see a badge, and verified people rank slightly higher in Matches. Verified means you could read a code sent to an OAU student address; it does not confirm that you are currently enrolled, who you are, or your age.
- **If you are an artist**: your artist name, the tracks and cover images you upload, and your artist application.

**What you do in the app**
- **Which tracks you played and when**, whether you chose to play them or they played in the music band at the top of Matches. Plays from the band are kept apart from the rest.
- **Which tracks you saved and which artist you follow.**
- **When you tapped an artist's name in the music band.**
- **Matches.** The people the app suggested to you, kept for 24 hours and then rebuilt. Every time you say hi to somebody or pass on them. When two people both say hi, that is recorded as a connection.
- **That you used the app, in outline**: which days you opened Ohun, which days you opened Matches, and which days you tapped out to WhatsApp or Instagram (which one, never whose). We use it to find out whether Ohun is worth coming back to. It never records another member.

**Safety records**
- **Blocks.** Who you blocked, and when. Unblocking does not delete the record; it notes that you unblocked.
- **Reports.** If you report a person or a track: which one, the reason you picked, anything you wrote (up to 500 characters), and that it was you.
- **Takedowns.** If a manager removes a photo or a track after a report: what was removed, what it was set to before, who removed it and when.
- **Suspensions.** If a member is suspended: who, when, who did it, and when it was lifted.

**Technical records**
- **Sign-in attempts.** To stop somebody hammering the sign-in form, Ohun counts attempts per address and per network. It stores a one-way digest of the address and of the IP address, never the values themselves.
- **Hosting records.** The services that run Ohun keep ordinary request logs, which include IP addresses.
- **Error reports.** When the app crashes, a report goes to Sentry: what failed and in which page, your browser type and the app version. Email addresses, contact handles, phone numbers and anything after a question mark in a web address are removed before it is sent, and nothing records your screen.
- **Problem reports.** If you use "Report a problem" in Settings, the team receives your message, your display name, the page you came from, the time, your browser and the app version, by email. Nothing is stored in the app.

# How long each is kept

- **Your email, name, taste, handles, consent record and invite link:** while your account exists. You can change your name, taste and handles at any time.
- **Photos:** until you remove them, which deletes the file. A photo a manager has taken down stays hidden, and the file is kept, until the decision is reversed or your account is deleted.
- **Tracks and covers:** while your account exists. Removing a track stops it being shown or played; the files are not deleted automatically yet.
- **Saves and follows:** until you undo them or delete your account.
- **Plays, band plays, band taps and the "used the app" days:** up to 12 months, then deleted.
- **Match suggestions:** 24 hours, then rebuilt.
- **Your hi and pass decisions and your connections:** while both accounts exist.
- **Blocks:** while both accounts exist.
- **Reports, takedowns and suspensions:** they are kept as a record and are not deleted when they are closed. A report you filed stays in the review queue when you delete your account, without your name on it. Closed reports, reversed takedowns and suspension records about you are deleted with your account. You cannot delete your account while a report about you is open or a takedown of your content is in force.
- **Artist applications:** while your account exists.
- **Your department, level, music skills and prompt answer:** while your account exists; you can change or clear them at any time.
- **Your OAU verification date and the scrambled version of your student email:** while your account exists. Deleting your account deletes both and frees that student address for another account. Suspending it does not. The code you are sent stops working after 10 minutes; the record of a waiting code (two scrambled values and the masked address) is replaced the next time you ask for a code and deleted with your account.
- **Sign-in attempt digests:** about a day, then deleted by a nightly clean-up.

# Who can see it

- **Other members** see your display name, whatever you add under About you, whether you are OAU verified, and your photos according to each photo's setting: Everyone, only people you have matched with, or nobody. They see the artists and songs you share with them if they are suggested to you, and your WhatsApp or Instagram handle only if you both said hi. They never see your email address or your student email address, your plays, who you blocked, or who reported whom.
- **Artists** see how many people played, saved and follow their tracks. They do not see who.
- **The person who invited you** sees two numbers about their link: how many joined and how many played something in their first week. They cannot see who.
- **Managers** see the reports waiting for review, with the reason and anything the reporter wrote, and never who wrote it. To review a report about a person they can see that person's photos set to Everyone or Matches only. They see artist applications, including the applicant's email address, and the invite links.
- **Admins** can do everything a manager can, and can also see the email addresses of managers and admins, change limits, lift suspensions and reverse takedowns.
- **The people who run Ohun** can read the database directly, which includes everything above, and which is the only way anybody can see who filed a report. We do not look unless there is a reason, such as a report or a fault.
- **The member who was reported or blocked** is never told who did it.

# Who else handles this data

Ohun runs on Supabase, which stores the data and sends sign-in emails through Resend. Resend also delivers the six-digit verification code to your student address. Vercel runs the app. Sentry receives error reports. Cloudflare runs the domain name and checks, with its Turnstile tool, that a request for a sign-in link comes from a person; it sees your browser and your IP address when the sign-in form loads. When you search for a song to pin, what you type is sent from your browser to Apple's iTunes Search. These services process data to run the service. Nothing is sold, and nothing is handed to an advertiser.

# What you can ask for

You can download a copy of your own data, and delete your account, yourself in Settings. Deleting your account deletes your profile, plays, saves, follows, decisions, blocks and everything else listed above, including your artist page, your tracks and your photo, audio and cover files; closed reports, reversed takedowns and suspension records that concern you are deleted with it, and reports you filed stay without your name. While the beta is running you can also ask us what is stored about you or to correct it.

# Getting in touch

A contact address has not been set up yet. It goes here before this draft is replaced.

# Open questions for the lawyer

- **Deleting an account is refused while a report about the person is open or a takedown of their content is in force, but closed reports and suspension records about them are deleted with the account.** A reported or suspended member could still delete their account afterwards to remove a closed record. Should some of it be kept?
- **Removed tracks and their files are not deleted automatically.** Should removal delete the files?
- **The 12-month deletion is done by hand** and is not scheduled yet.
- **Deleting an account is now self-serve,** and removes the member's photo, audio and cover files through the app. Is that enough as a written process?
- **The nightly clean-up of sign-in attempt digests** must be switched on for "about a day" to be true.
- **How long a reporter's identity should be kept,** and whether the reported person has any right to know.
- **Whether a takedown record, which keeps the path of a removed photo, needs its own retention limit.**
- **Whether the contact handles and photos shared after a match are covered by consent as written.**
- **Whether keeping a one-way scrambled version of a student email address, a masked version and a verification date is covered by the consent and notice as written, and whether "verified" is a claim that needs its own wording.**
- **Whether showing a member's department and level to people who are suggested to them needs its own notice.**
- **Whether the lawful basis, the data protection registration and the rules on 18 and over need anything not mentioned here.**
