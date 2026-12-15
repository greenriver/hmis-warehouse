// es5 compatible JS for public-facing static pages

$(function () {
  var form = document.querySelector('form');

  var handleError = function () {
    $('#spinnerModal').modal('hide');
    $('#errorModal').modal('show');
  }
  var handleSuccess = function () {
    $('#spinnerModal').modal('hide');
    form.reset();
    document.querySelector('main').remove();

    // If 'Family' selected, or we just submitted a non-HoH member to an existing household,
    // show the option to add another member in the Success modal.
    if (window.isFamilyHoH || window.isFamilyMember) {
      $('#addAnotherHouseholdMemberButton').show();
    }
    $('#successModal').modal('show');
  }

  $('.reload-button').on('click', function () {
    const url = new URL(window.location.href);
    window.location.href = url.origin + url.pathname; // drop hh_id param
  });

  $('#addAnotherHouseholdMemberButton').on('click', function () {
    const url = new URL(window.location.href);
    url.searchParams.set('hh_id', window.householdId);
    window.location.href = url.toString();
  });

  var captchaKey = appConfig.recaptchaKey;
  var presignUrl = appConfig.presignUrl;

  if (!appConfig.presignUrl) {
    throw new Error('missing configuration')
  }

  var toJsonFile= function (formData) {
    const content = JSON.stringify(formData);
    // fixme - should support ie11
    return new Blob([content], { type: 'application/json' });
  }

  var submitWithPresign = function (captchaToken) {
    var formData = {};
    $(form).serializeArray().forEach(function (item) {
      formData[item.name] = item.value;
    });

    if (window.householdId) {
      // If form collects household information, add householdId and relationshipToHoH to submission
      formData['Enrollment.householdId'] = window.householdId;
      if (!formData['Enrollment.relationshipToHoH']) {
        formData['Enrollment.relationshipToHoH'] = window.isFamilyMember ? 'DATA_NOT_COLLECTED' : 'SELF_HEAD_OF_HOUSEHOLD';
      }
    }

    // Request a presigned URL
    $.ajax({
      url: presignUrl, // NOTE: for local testing, this should be "/hmis_external_api/external_forms/presign"
      type: 'GET',
      contentType: 'application/json',
      data: { captchaToken: captchaToken },
      dataType: 'json', // needed because the server responds with content-type text/plain instead of json
      success: function (data) {
        // Submit the JSON data to the presigned URL
        $.ajax({
          url: data.presignedUrl,
          type: 'PUT',
          headers: {
            'Content-Type': 'application/json',
          },
          processData: false,
          contentType: false,
          data: toJsonFile(Object.assign(formData, {captcha_score: data.captchaScore})),
          success: function () {
            handleSuccess();
          },
          error: function () {
            handleError();
          }
        });
      },
      error: function () {
        handleError();
      }
    });
  }

  var submitWithCaptcha = function () {
    $('#spinnerModal').modal('show');

    // If reCAPTCHA didn't load or fails, submit without a token
    var submitWithoutCaptcha = function (error) {
      if (console && console.error) console.error(error);
      submitWithPresign(null);
    };

    // An ad blocker or network failure can stop the reCAPTCHA script from loading
    if (typeof grecaptcha === 'undefined') {
      submitWithoutCaptcha(new Error('reCAPTCHA did not load'));
      return;
    }

    grecaptcha.ready(function () {
      try {
        grecaptcha.execute(captchaKey, { action: 'submit' }).then(submitWithPresign, submitWithoutCaptcha);
      } catch (error) {
        submitWithoutCaptcha(error);
      }
    });
  };

  $('#confirmSubmitModalButton').on('click', submitWithCaptcha);

  // Required checkbox groups (data-required-checkbox-group): at least one checkbox must be checked.
  // The group validator owns the classes of the group's checkboxes and their hidden "0" twins. Other inputs in the
  // group, such as an "Other" text box, keep the generic validation.
  var REQUIRED_GROUP = '[data-required-checkbox-group]';
  var REQUIRED_GROUP_CHECKBOXES = REQUIRED_GROUP + ' input[type="checkbox"], ' +
    REQUIRED_GROUP + ' input[type="hidden"].form-check-input';

  var isInHiddenBlock = function (el) {
    return $(el).closest('.dependent-form-group:not(.visible)').length > 0;
  };

  var validateRequiredCheckboxGroup = function ($fieldset) {
    var $boxes = $fieldset.find('input[type="checkbox"]');
    var $feedback = $fieldset.children('.required-checkbox-group-feedback').children('.invalid-feedback');

    // Hidden by enable_when on the group or on a GROUP that contains it
    if (isInHiddenBlock($fieldset)) {
      $boxes.removeClass('is-valid is-invalid');
      $feedback.removeClass('d-block');
      return;
    }

    // A box hidden by its own enable_when is disabled, and doesn't count even if checked. If every box is hidden,
    // there is nothing to choose, so the group passes.
    var $enabledBoxes = $boxes.filter(':not(:disabled)');
    var groupValid = $enabledBoxes.length === 0 || $enabledBoxes.filter(':checked').length > 0;

    $boxes.each(function () {
      $(this).removeClass('is-valid is-invalid');
      if (isInHiddenBlock(this)) return;
      // checkValidity keeps a required child checkbox enforced
      $(this).addClass(groupValid && this.checkValidity() ? 'is-valid' : 'is-invalid');
    });
    $feedback.toggleClass('d-block', !groupValid);
  };

  $(REQUIRED_GROUP).find('input[type="checkbox"]').on('change', function () {
    validateRequiredCheckboxGroup($(this).closest(REQUIRED_GROUP));
  });

  form.addEventListener('submit', function (event) {
    event.preventDefault(); // Prevent the default form submission
    event.stopPropagation();

    $(REQUIRED_GROUP).each(function () {
      validateRequiredCheckboxGroup($(this));
    });

    $('.needs-validation').find('input,select,textarea').not(REQUIRED_GROUP_CHECKBOXES).each(function () {
      var isHidden = $(this).closest('.dependent-form-group:not(.visible)').length > 0
      if (isHidden) {
        // This element is hidden because it has conditional visibility, so we don't need to validate it and we can clear the validity status
        $(this).removeClass('is-valid is-invalid')
      } else {
        $(this).removeClass('is-valid is-invalid').addClass(this.checkValidity() ? 'is-valid' : 'is-invalid');
      }
    });

    // Ignore stale errors inside hidden conditional blocks, such as a date message set on focusout
    var invalid = $('.is-invalid').filter(function () {
      return $(this).closest('.dependent-form-group:not(.visible)').length === 0;
    });
    if (invalid.length) {
      // maybe we should show an alert here "please provide missing required values"
      // IE compat scroll
      const y = invalid.get(0).getBoundingClientRect().top + window.scrollY;
      window.scrollTo(0, y - 120);
    } else {
      $('#confirmSubmitModal').modal('show');
    }
  });

  $('.needs-validation').find('input,select,textarea').not(REQUIRED_GROUP_CHECKBOXES).on('focusout', function () {
    // check element validity and change class
    var isValid = this.checkValidity();
    $(this).removeClass('is-valid is-invalid').addClass(isValid ? 'is-valid' : 'is-invalid');
    // If this is a valid radio button, mark other radio options as valid too
    if (isValid && $(this).is(':radio')) {
      $('input[name="' + this.name + '"]').removeClass('is-valid is-invalid').addClass(isValid ? 'is-valid' : 'is-invalid');
    }
  });
});

window.addHouseholdTypeListener = function (individualOrFamilySelector) {
  // Generates a "household id" that is unlikely to have collisions among form submissions,
  // without using external library (uuid) or modern browser features (crypto)
  var generateHouseholdId = function () {
    // Keep the ID a constant length: "HH" + 13 (ms timestamp) + 13 (random hex-ish)
    var current = (new Date()).getTime().toString().slice(-13).padStart(13, '0')
    var rand = Math.random().toString(16).substring(2).padStart(13, '0').slice(-13)
    return String('HH' + current + rand).toUpperCase();
  }

  var setWindowHouseholdId = function () {
    var params = new URL(document.location.toString()).searchParams;
    var hh_id = params.get("hh_id");

    // If valid hh_id param exists, then we are adding a client to the same household
    // as the previous submission
    if (hh_id && hh_id.length === 28 && hh_id.substring(0, 2) === 'HH') {
      window.householdId = hh_id;
      window.isFamilyMember = true;
      window.isFamilyHoH = false;
      // Show alert indicating that the user is adding a new member to an existing household
      $('#householdWarning').show();
    } else {
      // Generate a new new household for this submission
      window.householdId = generateHouseholdId();
      window.isFamilyHoH = false; // don't know yet if this will be a family or individual
      window.isFamilyMember = false;
    }
  }
  // Set initial householdId on the window
  setWindowHouseholdId();

  // Listener for household type (Individual or Family)
  // See "Gotchas" in docs/features/hmis/hmis-external-forms.md
  //
  // Expected item attributes:
  //
  // { "link_id": "individual_or_family",
  //   "type": "CHOICE",
  //   "pick_list_options": [{"code": "Individual"}, {"code": "Family"}]
  // }
  var $hhTypeEl = $(individualOrFamilySelector); // Selector for "Individual or Family" radio buttons
  if (window.isFamilyMember) {
    // Form is for an existing household (hh_id present), so set to 'Family' and disable.
    $(individualOrFamilySelector + '[value="Family"]').prop('checked', true); // default to Family
    $hhTypeEl.prop('disabled', true);
    // Disabled radios aren't serialized, so send the locked choice in a hidden input with the same name
    $('<input type="hidden">')
      .attr('name', $hhTypeEl.attr('name'))
      .val('Family')
      .insertAfter($hhTypeEl.last());
    // Checking a radio from JS doesn't fire change, so blocks that depend on the household type wouldn't update
    $(individualOrFamilySelector + '[value="Family"]').trigger('change');
  } else {
    // Store Household type on the window so we have it after successful submission, to
    // decide whether to show the "Add another HHM" button.
    $hhTypeEl.on('change', function (event) {
      window.isFamilyHoH = event.target.value === 'Family' && !!event.target.checked;
    });
  }
}



// conditions: [{input_name: 'name', input_value: 'value'}, ...]
// targetSelector: selector for the item that is conditionally shown
// enableBehavior: 'ANY' or 'ALL' conditions must be met to show the target selector
window.addDependentGroup = function (conditions, targetSelector, enableBehavior) {
  enableBehavior = enableBehavior || 'ANY';
  var target = $(targetSelector); // the item with enable_when on it

  // note: special methods instead of using show() and hide() because
  // the .fade-effect class uses visibility:hidden
  var show = function () {
    target.addClass('visible');
    target.attr('aria-hidden', "false");
    // Inside a conditional block that is hidden, keep the inputs disabled. That block's show() enables them.
    if (target.parents('.dependent-form-group:not(.visible)').length > 0) return;
    // Leave inputs disabled in a conditional block nested in this one that is still hidden. Its own
    // addDependentGroup shows it, and keeps its .visible class while this block is hidden.
    var $inputsToEnable = target.find('input, select, textarea').filter(function () {
      return $(this).parentsUntil(target, '.dependent-form-group:not(.visible)').length === 0;
    });
    $inputsToEnable.prop('disabled', false);
  }
  var hide = function () {
    target.removeClass('visible');
    target.attr('aria-hidden', "true");
    target.find('input, select, textarea').prop('disabled', true);
  }

  // When *any* dependent item changes, this function will check all the conditions, and show/hide the target item accordingly.
  var onDependentItemChanged = function() {
    var evaluations = conditions.map(function (condition) {
      var $el = $('[name="' + condition.input_name + '"]:visible')

      // If the dependent item is a radio button item, we need to look at all the radio buttons with the same name, and find the one that is checked.
      if ($el.is(':radio')) {
        return $('[name="' + condition.input_name + '"]:checked').val() === condition.input_value;
      }
      if ($el.is(':checkbox')) {
        return $el.is(':checked') && $el.val() === condition.input_value;
      }
      return $el.val() === condition.input_value;
    });

    var meetsCondition = enableBehavior === 'ALL' ? evaluations.every(Boolean) : evaluations.some(Boolean)
    meetsCondition ? show() : hide();
  }

  // add change listener to all dependent fields
  conditions.forEach(function (condition) {
    $('[name="' + condition.input_name+ '"]').on('change', onDependentItemChanged);
  });

  // show or hide the conditional item based on the current answers
  onDependentItemChanged();
}
