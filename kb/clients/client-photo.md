---
title: Add, change or remove a client's photo in Open Path HMIS
summary: Upload, replace or remove the photo that appears on a client's profile.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
search_terms:
  - picture
  - image
  - headshot
  - delete
  - update
sources:
  - app/models/concerns/client_file_base.rb
  - drivers/hmis/app/graphql/mutations/delete_client_image.rb
  - drivers/hmis/app/graphql/mutations/update_client_image.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/lib/form_data/default/fragments/client_photo.json
---

You need permission to view client photos and to edit clients. If the client's profile has no space for a photo, you don't have permission to view that client's photo. If nothing appears when you point to the photo, you don't have permission to edit the client.

To add a photo while you create a client's record, use the **Image** section of the form in [Add a new client](add-a-client.md).

## Add or change the photo

1. [Search for the client](search-for-a-client.md) and open their profile.
2. If there's already a photo, point to it and select **Update Photo**. If not, point to **No Client Photo** and select **Add Client Photo**.

   ![Client's profile with the Update Photo label showing over the photo](images/client-photo-1.png)

3. Drag an image into the box, or select **Click to upload** and choose one. It must be a PNG, JPG or GIF file of up to 12 MB.
4. Check the image. To choose a different one, select **Clear** under the file name.

   ![Upload Client Photo window with the current photo, the new photo, and the Clear, Cancel and Save buttons](images/client-photo-2.png)

5. Select **Save**. The photo appears on the client's profile and above the menu on the left.

## Remove the photo

1. On the client's profile, point to the photo and select **Update Photo**.
2. Check that you have the right client, because the next step removes the photo without asking you to confirm.
3. Under **Current Photo**, select **Remove Photo**. The window closes. You don't need to select **Save**.
