"""What can go wrong between the computer and the headphones."""


class HeadsetError(Exception):
    """Base class of the errors of this daemon."""


class LinkError(HeadsetError):
    """The connection to the controls could not be made, or was lost."""


class SilentError(HeadsetError):
    """The headphones did not answer in time."""


class RefusedError(HeadsetError):
    """The headphones, or this model, do not take the value."""


class WrongModelError(HeadsetError):
    """The device has the name of a known model, but is another one."""
