---
title: Upload and manage client files in Open Path HMIS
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
  - birth certificate
  - consent form
  - release of information
  - remove
sources:
  - app/models/concerns/client_file_base.rb
  - drivers/hmis/app/controllers/hmis/client_files_controller.rb
  - drivers/hmis/app/graphql/types/hmis_schema/file.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_file_policy.rb
  - drivers/hmis/app/models/hmis/file.rb
  - drivers/hmis/lib/form_data/default/records/file.json
---

Open the client's profile and select **Files** in the menu. If you don't see it, either an administrator hasn't turned on client files in Open Path HMIS, or you don't have permission to view them.

A file uploaded in an assessment stays with the assessment and isn't listed here.

## Upload a file

You need permission to manage client files. If you don't see **Upload File**, you don't have that permission for the client.

1. Select **Upload File**.
2. Under **Attachment**, choose one file of up to 12 MB.
3. Choose one or more **File Tags** to say what the document is.
4. Add a **Note** if it helps.
5. Use **Enrollment** and **Confidential File?** to set who can open the file, as described in "Who can open a file" below. If you choose **Yes** for **Confidential File?**, you can't open, change or delete the file afterward unless you have permission to view confidential files or to manage your own files.

   ![Upload File form with a file attached, a tag and a note filled in, and Confidential File set to No](images/client-files-1.png)

6. Select **Upload File** at the bottom of the form. The file appears at the top of the **Files** list.

Your form may have different fields.

## Who can open a file

The **Enrollment** and **Confidential File?** fields together decide which permissions someone needs to open the file, and in which projects:

| Enrollment | Confidential File? **No** | Confidential File? **Yes** |
|---|---|---|
| Left blank | Permission to view client files, in any project where the client is or was enrolled | Permission to view confidential files, in any project where the client is or was enrolled |
| Chosen | Permission to view enrollment details and client files, in that enrollment's project | Permission to view enrollment details and confidential files, in that enrollment's project |

If the client has no enrollments, having the permission in any project is enough.

People who can manage their own files can always open the ones they uploaded.

If someone can't view files for the enrollment you choose, the file isn't in their list. If they can view client files but not confidential ones, a confidential file is listed as **Confidential File**, without its name, tags or note, and they can't select it.

![Files list with one confidential file that the viewer can't open, and one file they can](images/client-files-2.png)

## Open, change or delete a file

Select a file to see its details and a preview. Only PDF, JPG and PNG files have a preview.

![File details with the Download, Edit and Delete buttons above the tags, note and preview](images/client-files-3.png)

**Download** opens the file in a new browser tab, where you can save or print it. If your browser can't display that type of file, it saves a copy.

With permission to manage the file, you can also select:

- **Edit**, to change its tags, note or who can open it. Select **Save Changes** when you finish. To replace the document itself, upload a new file and delete the old one.
- **Delete**, then **Yes, delete File**. This can't be undone. If the file is on the wrong client's record, upload it to the right one and delete it here.

Some people can manage only the files they uploaded themselves. If you don't see **Edit** or **Delete**, you don't have permission to manage that file.
