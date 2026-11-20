#define COBJMACROS
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif

#include <windows.h>
#include <ole2.h>
#include <stdio.h>

static const WCHAR *standard_format_name(UINT format)
{
    switch (format)
    {
    case CF_TEXT: return L"CF_TEXT";
    case CF_BITMAP: return L"CF_BITMAP";
    case CF_METAFILEPICT: return L"CF_METAFILEPICT";
    case CF_SYLK: return L"CF_SYLK";
    case CF_DIF: return L"CF_DIF";
    case CF_TIFF: return L"CF_TIFF";
    case CF_OEMTEXT: return L"CF_OEMTEXT";
    case CF_DIB: return L"CF_DIB";
    case CF_PALETTE: return L"CF_PALETTE";
    case CF_PENDATA: return L"CF_PENDATA";
    case CF_RIFF: return L"CF_RIFF";
    case CF_WAVE: return L"CF_WAVE";
    case CF_UNICODETEXT: return L"CF_UNICODETEXT";
    case CF_ENHMETAFILE: return L"CF_ENHMETAFILE";
    case CF_HDROP: return L"CF_HDROP";
    case CF_LOCALE: return L"CF_LOCALE";
    case CF_DIBV5: return L"CF_DIBV5";
    default: return NULL;
    }
}

static BOOL check_ole_dib(IDataObject *object, UINT format)
{
    FORMATETC fmt = {format, NULL, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM med = {0};
    const BITMAPINFOHEADER *header = NULL;
    SIZE_T size = 0;
    BOOL valid = FALSE;
    HRESULT hr;

    if (!IsClipboardFormatAvailable(format)) return TRUE;
    hr = IDataObject_GetData(object, &fmt, &med);
    if (SUCCEEDED(hr) && med.tymed == TYMED_HGLOBAL && med.hGlobal)
    {
        size = GlobalSize(med.hGlobal);
        if (size >= sizeof(*header)) header = GlobalLock(med.hGlobal);
        if (header)
        {
            valid = header->biSize >= sizeof(*header) && header->biSize <= size &&
                    header->biWidth > 0 && header->biHeight != 0;
            GlobalUnlock(med.hGlobal);
        }
    }
    wprintf(L"ole-get format=%ls hr=0x%08lx tymed=%lu size=%Iu valid=%d\n",
            standard_format_name(format), (unsigned long)hr, med.tymed, size, valid);
    if (SUCCEEDED(hr)) ReleaseStgMedium(&med);
    return valid;
}

int wmain(void)
{
    UINT format = 0;
    UINT png_format;
    unsigned int count = 0;
    BOOL image_data_ok = TRUE;
    HRESULT hr;

    png_format = RegisterClipboardFormatW(L"PNG");

    if (!OpenClipboard(NULL))
    {
        fwprintf(stderr, L"OpenClipboard failed: %lu\n", GetLastError());
        return 1;
    }

    wprintf(L"image-availability bitmap=%d dib=%d dibv5=%d enhmetafile=%d tiff=%d hdrop=%d\n",
            IsClipboardFormatAvailable(CF_BITMAP),
            IsClipboardFormatAvailable(CF_DIB),
            IsClipboardFormatAvailable(CF_DIBV5),
            IsClipboardFormatAvailable(CF_ENHMETAFILE),
            IsClipboardFormatAvailable(CF_TIFF),
            IsClipboardFormatAvailable(CF_HDROP));
    wprintf(L"registered-png id=%u available=%d\n", png_format,
            png_format ? IsClipboardFormatAvailable(png_format) : 0);

    {
        HANDLE dib = GetClipboardData(CF_DIB);
        const BITMAPINFOHEADER *header = dib ? GlobalLock(dib) : NULL;
        if (header)
        {
            wprintf(L"dib width=%ld height=%ld planes=%u bitcount=%u compression=%lu image-size=%lu header-size=%lu\n",
                    header->biWidth, header->biHeight, header->biPlanes,
                    header->biBitCount, header->biCompression,
                    header->biSizeImage, header->biSize);
            GlobalUnlock(dib);
        }
        else
            wprintf(L"dib-header=unavailable error=%lu\n", GetLastError());
    }

    {
        HBITMAP bitmap = (HBITMAP)GetClipboardData(CF_BITMAP);
        BITMAP metadata = {0};
        if (bitmap && GetObjectW(bitmap, sizeof(metadata), &metadata) == sizeof(metadata))
            wprintf(L"bitmap width=%ld height=%ld planes=%u bitcount=%u row-bytes=%ld\n",
                    metadata.bmWidth, metadata.bmHeight, metadata.bmPlanes,
                    metadata.bmBitsPixel, metadata.bmWidthBytes);
        else
            wprintf(L"bitmap-metadata=unavailable error=%lu\n", GetLastError());
    }

    {
        HENHMETAFILE metafile = (HENHMETAFILE)GetClipboardData(CF_ENHMETAFILE);
        ENHMETAHEADER header = {0};
        if (metafile && GetEnhMetaFileHeader(metafile, sizeof(header), &header) == sizeof(header))
            wprintf(L"enhmetafile bytes=%lu records=%lu frame=%ldx%ld\n",
                    header.nBytes, header.nRecords,
                    header.rclFrame.right - header.rclFrame.left,
                    header.rclFrame.bottom - header.rclFrame.top);
        else
            wprintf(L"enhmetafile-metadata=unavailable error=%lu\n", GetLastError());
    }

    SetLastError(ERROR_SUCCESS);
    while ((format = EnumClipboardFormats(format)))
    {
        const WCHAR *name = standard_format_name(format);
        WCHAR registered_name[256] = L"";
        HANDLE data;
        SIZE_T size = 0;

        if (!name && format >= 0xc000 &&
            GetClipboardFormatNameW(format, registered_name, ARRAYSIZE(registered_name)))
            name = registered_name;
        if (!name) name = L"<unnamed>";

        data = NULL;
        if (format < 0xc000)
        {
            data = GetClipboardData(format);
            if (data && format != CF_BITMAP && format != CF_PALETTE &&
                format != CF_ENHMETAFILE && format != CF_METAFILEPICT)
                size = GlobalSize(data);
        }
        wprintf(L"format=%u name=%ls available=1 size=%Iu\n", format, name, size);
        count++;
    }
    if (GetLastError() != ERROR_SUCCESS)
        fwprintf(stderr, L"EnumClipboardFormats failed: %lu\n", GetLastError());

    CloseClipboard();
    wprintf(L"format-count=%u\n", count);

    hr = OleInitialize(NULL);
    if (SUCCEEDED(hr))
    {
        IDataObject *object = NULL;
        FORMATETC format_dib = {CF_DIB, NULL, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
        FORMATETC format_bitmap = {CF_BITMAP, NULL, DVASPECT_CONTENT, -1, TYMED_GDI};
        FORMATETC format_enhmetafile = {
            CF_ENHMETAFILE, NULL, DVASPECT_CONTENT, -1, TYMED_ENHMF
        };

        hr = OleGetClipboard(&object);
        wprintf(L"ole-get-clipboard=0x%08lx\n", (unsigned long)hr);
        if (SUCCEEDED(hr) && object)
        {
            wprintf(L"ole-query dib=0x%08lx bitmap=0x%08lx enhmetafile=0x%08lx\n",
                    (unsigned long)IDataObject_QueryGetData(object, &format_dib),
                    (unsigned long)IDataObject_QueryGetData(object, &format_bitmap),
                    (unsigned long)IDataObject_QueryGetData(object, &format_enhmetafile));
            if (!check_ole_dib(object, CF_DIB)) image_data_ok = FALSE;
            if (!check_ole_dib(object, CF_DIBV5)) image_data_ok = FALSE;
            IDataObject_Release(object);
        }
        else
            image_data_ok = FALSE;
        OleUninitialize();
    }
    else
    {
        wprintf(L"ole-initialize=0x%08lx\n", (unsigned long)hr);
        image_data_ok = FALSE;
    }
    return image_data_ok ? 0 : 2;
}
