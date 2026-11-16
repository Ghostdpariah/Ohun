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
- **Reports, takedowns and suspensions:** they are kept as a record and are not deleted when they are closed. They are deleted when the account of the reporter or of the person they concern is deleted.
- **Artist applications:** while your account exists.
- **Sign-in attempt digests:** about a day, then deleted by a nightly clean-up.

# Who can see it

- **Other members** see your display name, and your photos according to each photo's setting: Everyone, only people you have matched with, or nobody. They see the artists and songs you share with them if they are suggested to you, and your WhatsApp or Instagram handle only if you both said hi. They never see your email address, your plays, who you blocked, or who reported whom.
- **Artists** see how many people played, saved and follow their tracks. They do not see who.
- **The person who invited you** sees two numbers about their link: how many joined and how many played something in their first week. They cannot see who.
- **Managers** see the reports waiting for review, with the reason and anything the reporter wrote, and never who wrote it. To review a report about a person they can see that person's photos set to Everyone or Matches only. They see artist applications, including the applicant's email address, and the invite links.
- **Admins** can do everything a manager can, and can also see the email addresses of managers and admins, change limits, lift suspensions and reverse takedowns.
- **The people who run Ohun** can read the database directly, which includes everything above, and which is the only way anybody can see who filed a report. We do not look unless there is a reason, such as a report or a fault.
- **The member who was reported or blocked** is never told who did it.

# Who else handles this data

Ohun runs on Supabase, which stores the data and sends sign-in emails through Resend. Vercel runs the app. Sentry receives error reports. Cloudflare runs the domain name and checks, with its Turnstile tool, that a request for a sign-in link comes from a person; it sees your browser and your IP address when the sign-in form loads. When you search for a song to pin, what you type is sent from your browser to Apple's iTunes Search. These services process data to run the service. Nothing is sold, and nothing is handed to an advertiser.

# What you can ask for

While the beta is running, ask us and we will tell you what is stored about you, correct it, or delete your account and everything attached to it. Deleting your account deletes your profile, plays, saves, follows, decisions, blocks, reports you filed and everything else listed above, and the reports, takedown records and suspension records that concern you. Your photo, audio and cover files are removed from storage as a separate step.

# Getting in touch

A contact address has not been set up yet. It goes here before this draft is replaced.

# Open questions for the lawyer

- **Deleting an account deletes the reports and suspension records about that person.** A reported or suspended member could delete their account to remove the record. Should some of it be kept?
- **Removed tracks and their files are not deleted automatically.** Should removal delete the files?
- **The 12-month deletion is done by hand** and is not scheduled yet.
- **Deleting an account is done by hand,** and removing the stored photo, audio and cover files is a separate manual step, because the database cannot delete them. It needs a written process.
- **The nightly clean-up of sign-in attempt digests** must be switched on for "about a day" to be true.
- **How long a reporter's identity should be kept,** and whether the reported person has any right to know.
- **Whether a takedown record, which keeps the path of a removed photo, needs its own retention limit.**
- **Whether the contact handles and photos shared after a match are covered by consent as written.**
- **Whether the lawful basis, the data protection registration and the rules on 18 and over need anything not mentioned here.**
