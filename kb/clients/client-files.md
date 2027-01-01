---
title: Upload and manage client files in HMIS
summary: Store documents such as IDs and signed forms with a client's record, and control who can open them.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-files
search_terms:
  - scan
  - paperwork
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_file_policy.rb
  - drivers/hmis/app/models/hmis/file.rb
  - drivers/hmis/lib/form_data/default/records/file.json
---

Open the client's profile and select **Files** in the menu. You may not see it if your installation doesn't store client files or you don't have permission to view them.

## Upload a file

You need permission to manage client files.

1. Select **Upload File**.
2. Under **Attachment**, choose a file of up to 12 MB.
3. Choose one or more **File Tags** to say what the document is.
4. Set who can open it, and add a **Note** if it helps.
5. Select **Upload File**.

Your installation's form may have different fields. By default, two of them limit who can open the file:

| Field | Who can open the file |
|---|---|
| **Enrollment** | People who can view the enrollment you choose |
| **Confidential File?** | People with permission to view confidential files |

People without permission to view confidential files can still see that one exists, but not its name. People who can manage their own files can always open the ones they uploaded.

## Open, change or delete a file

Select a file to preview it. **Download** saves a copy.

With permission to manage the file, you can also select:

- **Edit**, to change its tags, note or access. To replace the document itself, upload a new file and delete the old one.
- **Delete**, then **Yes, delete File**. This can't be undone.

Some people can manage only the files they uploaded themselves.
